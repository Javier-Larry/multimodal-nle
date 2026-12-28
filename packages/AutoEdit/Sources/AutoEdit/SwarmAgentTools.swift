import EditTools
import Foundation
import Swarm
import TimelineCore

// swiftlint:disable file_length

// The Swarm tool layer is a thin adapter: Swarm owns the model loop, streaming
// and tool-call protocol, while `EditTools.ToolEngine` stays the single
// authority for timeline mutations. The broker below executes each model tool
// batch as one atomic `ToolPlan` before Swarm hands control back to the model.

// MARK: - JSON bridging

enum SwarmAgentJSON {
    static func jsonValue(from value: SendableValue) -> JSONValue {
        switch value {
        case .null:
            return .null
        case let .bool(flag):
            return .bool(flag)
        case let .int(number):
            return .integer(Int64(number))
        case let .double(number):
            return .number(number)
        case let .string(text):
            return .string(text)
        case let .array(items):
            return .array(items.map(jsonValue(from:)))
        case let .dictionary(pairs):
            return .object(pairs.mapValues(jsonValue(from:)))
        }
    }

    static func jsonValue(from arguments: [String: SendableValue]) -> JSONValue {
        .object(arguments.mapValues(jsonValue(from:)))
    }

    static func sendableValue(from value: JSONValue) -> SendableValue {
        switch value {
        case .null:
            return .null
        case let .bool(flag):
            return .bool(flag)
        case let .integer(number):
            return .int(Int(number))
        case let .number(number):
            return .double(number)
        case let .string(text):
            return .string(text)
        case let .array(items):
            return .array(items.map(sendableValue(from:)))
        case let .object(pairs):
            return .dictionary(pairs.mapValues(sendableValue(from:)))
        }
    }

    static func object(_ value: JSONValue?) -> [String: JSONValue]? {
        guard case let .object(pairs)? = value else { return nil }
        return pairs
    }

    static func array(_ value: JSONValue?) -> [JSONValue]? {
        guard case let .array(items)? = value else { return nil }
        return items
    }

    static func string(_ value: JSONValue?) -> String? {
        guard case let .string(text)? = value else { return nil }
        return text
    }

    static func bool(_ value: JSONValue?) -> Bool? {
        guard case let .bool(flag)? = value else { return nil }
        return flag
    }

    static func integer(_ value: JSONValue?) -> Int64? {
        guard case let .integer(number)? = value else { return nil }
        return number
    }

    static func encodeJSONValue(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    static func encodeToolResult(_ result: EditTools.ToolResult) -> String {
        guard let data = try? JSONEncoder().encode(result),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"ok\":false,\"error\":{\"code\":\"internal_error\",\"message\":\"cannot encode result\"}}"
        }
        return text
    }

    /// Single-line preview for UI step logs: no newlines, bounded length.
    static func truncated(_ raw: String, limit: Int = 120) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        guard cleaned.count > limit else { return cleaned }
        return String(cleaned.prefix(max(0, limit - 1))) + "…"
    }

    static func compactString(_ value: JSONValue, limit: Int = 120) -> String {
        truncated(encodeJSONValue(value), limit: limit)
    }

    /// Stable key used to match Swarm's normalized tool arguments back to the
    /// results produced when the batch was registered. Sorted keys make the key
    /// independent of dictionary ordering.
    static func canonicalKey(_ arguments: [String: SendableValue]) -> String {
        encodeJSONValue(jsonValue(from: arguments))
    }
}

// MARK: - JSON schema -> Swarm tool parameters

enum SwarmAgentSchema {
    /// Translates our authoritative JSON-schema tool definitions into Swarm's
    /// `ToolParameter` tree. Swarm renders its wire schema from the same tree,
    /// so keeping types (including enums and nested objects) preserves the
    /// model-facing contract as closely as Swarm's parameter model allows.
    static func parameters(from schema: JSONValue) -> [ToolParameter] {
        guard let root = SwarmAgentJSON.object(schema),
              let properties = SwarmAgentJSON.object(root["properties"]) else {
            return []
        }
        let required = Set((SwarmAgentJSON.array(root["required"]) ?? []).compactMap { SwarmAgentJSON.string($0) })
        return properties.keys.sorted().map { key in
            let property = properties[key] ?? .null
            let description = SwarmAgentJSON.string(SwarmAgentJSON.object(property)?["description"]) ?? ""
            return ToolParameter(
                name: key,
                description: description,
                type: parameterType(from: property),
                isRequired: required.contains(key)
            )
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func parameterType(from schema: JSONValue) -> ToolParameter.ParameterType {
        guard let root = SwarmAgentJSON.object(schema) else { return .any }
        if let enumValues = SwarmAgentJSON.array(root["enum"]) {
            let strings = enumValues.compactMap { SwarmAgentJSON.string($0) }
            if !strings.isEmpty, strings.count == enumValues.count {
                return .oneOf(strings)
            }
            return .any
        }
        guard let typeName = SwarmAgentJSON.string(root["type"]) else { return .any }
        switch typeName {
        case "string":
            return .string
        case "integer":
            return .int
        case "number":
            return .double
        case "boolean":
            return .bool
        case "array":
            if let items = root["items"] {
                return .array(elementType: parameterType(from: items))
            }
            return .array(elementType: .any)
        case "object":
            let nested = parameters(from: schema)
            return nested.isEmpty ? .any : .object(properties: nested)
        default:
            return .any
        }
    }
}

// MARK: - Batching

struct SwarmBrokerCall: Sendable {
    let id: String
    let name: String
    let arguments: [String: SendableValue]
    let jsonArguments: JSONValue
}

/// Signals that the run must stop after repeated rejected tool turns. Thrown
/// from the tool so Swarm aborts with `AgentError.toolFailure`; the run loop
/// maps it to `didReachLimit` plus the same summary the old loop produced.
struct SwarmToolAbort: Error, LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

/// One tool batch per model turn: records the pending calls, executes the
/// whole batch atomically, and hands Swarm the cached result when each tool's
/// `execute` runs in order. Swarm's `ToolExecutionEngine` already emits the
/// started/finished events, so this only owns execution and bookkeeping.
actor SwarmAgentRunBroker { // swiftlint:disable:this type_body_length
    private let request: SwarmAgentRequest
    private let responder: any SwarmAgentResponder
    private let hostRunner: AgentHostToolRunner
    private let parametersByName: [String: [ToolParameter]]
    private var engine: ToolEngine
    private var callCounter = 0
    private var repairFailures = 0
    private var abortMessage: String?
    private var pending: [String: [(key: String, json: String)]] = [:]
    private var stepRecords: [AgentStep] = []
    private var toolCallNames: [String] = []

    init(
        request: SwarmAgentRequest,
        responder: any SwarmAgentResponder,
        parametersByName: [String: [ToolParameter]]
    ) {
        self.request = request
        self.responder = responder
        self.hostRunner = AgentHostToolRunner(context: request.hostTools ?? AgentHostToolContext())
        self.parametersByName = parametersByName
        self.engine = ToolEngine(
            project: request.project,
            timelineVersion: request.timelineVersion
        )
    }

    // MARK: State for the run loop

    func currentProject() -> Project {
        engine.project
    }

    func timelineVersion() -> Int {
        engine.timelineVersion
    }

    func currentAbortMessage() -> String? {
        abortMessage
    }

    func beginSegment() {
        pending.removeAll()
    }

    func drainSteps() -> [AgentStep] {
        defer { stepRecords.removeAll() }
        return stepRecords
    }

    func drainToolCalls() -> [String] {
        defer { toolCallNames.removeAll() }
        return toolCallNames
    }

    // MARK: Batch registration / result hand-off

    /// Called by `SwarmBatchingProvider` before Swarm sees a response with tool
    /// calls, so the atomic batch has executed by the time Swarm runs the tools.
    func registerPendingBatch(_ calls: [InferenceResponse.ParsedToolCall]) async {
        guard !calls.isEmpty else { return }
        let brokerCalls: [SwarmBrokerCall] = calls.map { call in
            callCounter += 1
            return SwarmBrokerCall(
                id: call.id ?? "swarm-call-\(callCounter)",
                name: call.name,
                arguments: call.arguments,
                jsonArguments: SwarmAgentJSON.jsonValue(from: call.arguments)
            )
        }
        let results = await executeBatch(brokerCalls)
        for (index, call) in brokerCalls.enumerated() {
            let key = normalizedKey(name: call.name, arguments: call.arguments)
                ?? SwarmAgentJSON.canonicalKey(call.arguments)
            pending[call.name, default: []].append((key: key, json: results[index].json))
        }
    }

    /// Swarm asks each tool for its result; match the normalized arguments
    /// against the batch computed for this turn. Results are consumed FIFO so
    /// duplicate identical calls in one batch keep their order.
    func takeResult(name: String, arguments: [String: SendableValue]) async -> String {
        let key = normalizedKey(name: name, arguments: arguments)
            ?? SwarmAgentJSON.canonicalKey(arguments)
        if var queue = pending[name], !queue.isEmpty {
            let index = queue.firstIndex { $0.key == key } ?? 0
            let entry = queue.remove(at: index)
            pending[name] = queue.isEmpty ? nil : queue
            return entry.json
        }
        // Defensive fallback: a call reached execute without being registered
        // (should not happen with the batching provider). Execute it alone.
        let brokerCall = SwarmBrokerCall(
            id: "swarm-call-unregistered",
            name: name,
            arguments: arguments,
            jsonArguments: SwarmAgentJSON.jsonValue(from: arguments)
        )
        let results = await executeBatch([brokerCall])
        return results.first?.json ?? "{}"
    }

    private func normalizedKey(name: String, arguments: [String: SendableValue]) -> String? {
        guard let parameters = parametersByName[name] else { return nil }
        let probe = SwarmAgentTool(name: name, description: "", parameters: parameters, broker: self)
        guard let normalized = try? probe.normalizeArguments(arguments) else { return nil }
        return SwarmAgentJSON.canonicalKey(normalized)
    }

    // MARK: Batch execution

    private func executeBatch(_ calls: [SwarmBrokerCall]) async -> [(id: String, json: String)] {
        toolCallNames.append(contentsOf: calls.map(\.name))
        let names = calls.map(\.name)
        if names.contains("ask_user") {
            guard names.count == 1 else {
                return reject(
                    calls,
                    error: ToolError(
                        .invalidArgument,
                        "ask_user must be called alone in its own turn, not mixed with other tools."
                    )
                )
            }
            return await executeAskUser(calls[0])
        }
        let hostFlags = names.map { hostRunner.handles($0) }
        if hostFlags.contains(true) {
            guard hostFlags.allSatisfy({ $0 }) else {
                return reject(
                    calls,
                    error: ToolError(
                        .invalidArgument,
                        "Host tools (terminal/web_search) must be called in their own turn without timeline edits."
                    )
                )
            }
            return await executeHostBatch(calls)
        }
        if let unknown = names.first(where: { ToolCatalog.entry(named: $0) == nil }) {
            return reject(
                calls,
                error: ToolError(.invalidArgument, "Tool \(unknown) is not available in this runtime.")
            )
        }
        return executeTimelineBatch(calls)
    }

    private func executeTimelineBatch(_ calls: [SwarmBrokerCall]) -> [(id: String, json: String)] {
        let version = engine.timelineVersion
        let cues = CueSheet.make(
            project: engine.project,
            sequenceID: request.sequenceID,
            assets: request.assets.map { (id: $0.id, label: $0.label) },
            frameRate: request.frameRate
        )
        var invocations: [EditTools.ToolInvocation] = []
        var resolved: [JSONValue] = []
        do {
            for call in calls {
                let arguments = try cues.resolve(tool: call.name, arguments: call.jsonArguments)
                invocations.append(try EditTools.ToolInvocation.make(tool: call.name, arguments: arguments))
                resolved.append(arguments)
            }
        } catch let error as ToolError {
            return reject(calls, error: error, resolvedArguments: resolved)
        } catch {
            return reject(calls, error: ToolError(.invalidArgument, "\(error)"), resolvedArguments: resolved)
        }
        let plan = EditTools.ToolPlan(
            planID: UUID(),
            expectedTimelineVersion: version,
            invocations: invocations
        )
        let result = engine.apply(plan)
        recordStep(calls: calls, resolved: resolved, result: result)
        let payload = SwarmAgentJSON.encodeToolResult(result)
        if !result.isOK {
            let error = result.error ?? ToolError(.internalError, "unknown failure")
            noteFailure(error)
        }
        return calls.map { ($0.id, payload) }
    }

    private func executeAskUser(_ call: SwarmBrokerCall) async -> [(id: String, json: String)] {
        let args = SwarmAgentJSON.object(call.jsonArguments) ?? [:]
        let prompt = (SwarmAgentJSON.string(args["prompt"]) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            return reject([call], error: ToolError(.invalidArgument, "ask_user requires a non-empty prompt."))
        }
        let options = (SwarmAgentJSON.array(args["options"]) ?? [])
            .compactMap { SwarmAgentJSON.string($0) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let allowsFreeText = SwarmAgentJSON.bool(args["allows_free_text"]) ?? true
        let question = SwarmAgentQuestion(
            prompt: prompt,
            options: options,
            allowsFreeText: allowsFreeText
        )
        request.onEvent(.question(question))
        let answer = await responder.answer(to: question)
        let text = answer ?? "用户取消了回答"
        let result = EditTools.ToolResult(
            isOK: true,
            timelineVersion: engine.timelineVersion,
            result: .object([
                "answer": .string(text),
                "cancelled": .bool(answer == nil)
            ])
        )
        stepRecords.append(
            AgentStep(
                index: 0,
                assistantText: nil,
                calls: [stepCall(call, resolved: nil)],
                toolResult: result,
                usage: .zero
            )
        )
        let payload = SwarmAgentJSON.encodeToolResult(result)
        return [(call.id, payload)]
    }

    // swiftlint:disable:next function_body_length
    private func executeHostBatch(_ calls: [SwarmBrokerCall]) async -> [(id: String, json: String)] {
        var outputs: [(id: String, json: String)] = []
        var stepCalls: [AgentStepCall] = []
        var callResults: [EditTools.ToolResult] = []
        var firstError: ToolError?
        for call in calls {
            let args = SwarmAgentJSON.object(call.jsonArguments) ?? [:]
            let approval = SwarmAgentApprovalRequest(
                toolName: call.name,
                summary: hostSummary(call: call, args: args),
                detail: SwarmAgentJSON.compactString(call.jsonArguments, limit: 240)
            )
            // Every risky/host tool call is gated on explicit user consent; the
            // Swarm lean core has no built-in approval hook, so the gate lives
            // in this executor and suspends inside the Swarm tool turn.
            request.onEvent(.approval(approval))
            let approved = await responder.approve(approval)
            stepCalls.append(stepCall(call, resolved: call.jsonArguments))
            if approved {
                let result = hostRunner.execute(
                    tool: call.name,
                    arguments: call.jsonArguments,
                    timelineVersion: engine.timelineVersion
                )
                callResults.append(result)
                if !result.isOK, firstError == nil {
                    firstError = result.error ?? ToolError(.internalError, "host tool failed")
                }
                outputs.append((call.id, SwarmAgentJSON.encodeToolResult(result)))
            } else {
                let message = "用户拒绝了本次 \(call.name) 调用，工具未执行。请不要假设联网结果存在；如果无法完成，请向用户说明或改用已导入素材。"
                let denial = EditTools.ToolResult(
                    isOK: false,
                    timelineVersion: engine.timelineVersion,
                    error: ToolError(.invalidArgument, message)
                )
                callResults.append(denial)
                outputs.append((call.id, denialJSON(message)))
            }
        }
        let stepResult: EditTools.ToolResult?
        if let firstError {
            stepResult = EditTools.ToolResult(
                isOK: false,
                timelineVersion: engine.timelineVersion,
                error: firstError
            )
        } else {
            stepResult = callResults.last
        }
        stepRecords.append(
            AgentStep(
                index: 0,
                assistantText: nil,
                calls: stepCalls,
                toolResult: stepResult,
                usage: .zero
            )
        )
        if let firstError {
            noteFailure(firstError)
        }
        return outputs
    }

    private func denialJSON(_ message: String) -> String {
        SwarmAgentJSON.encodeJSONValue(
            .object([
                "ok": .bool(false),
                "timeline_version": .integer(Int64(engine.timelineVersion)),
                "error": .object([
                    "code": .string("user_denied"),
                    "message": .string(message)
                ])
            ])
        )
    }

    private func hostSummary(call: SwarmBrokerCall, args: [String: JSONValue]) -> String {
        if call.name == "web_search" {
            let query = SwarmAgentJSON.string(args["query"]) ?? ""
            return SwarmAgentJSON.truncated("联网搜索：\(query)", limit: 120)
        }
        if call.name == "terminal" {
            if let command = SwarmAgentJSON.string(args["command"]), !command.isEmpty {
                return SwarmAgentJSON.truncated("下载文件：\(command)", limit: 120)
            }
            if let url = SwarmAgentJSON.string(args["url"]), !url.isEmpty {
                return SwarmAgentJSON.truncated("下载文件：\(url)", limit: 120)
            }
        }
        return SwarmAgentJSON.truncated(
            "\(call.name)：\(SwarmAgentJSON.compactString(call.jsonArguments, limit: 300))",
            limit: 120
        )
    }

    // MARK: Bookkeeping

    private func reject(
        _ calls: [SwarmBrokerCall],
        error: ToolError,
        resolvedArguments: [JSONValue] = []
    ) -> [(id: String, json: String)] {
        let result = EditTools.ToolResult(
            isOK: false,
            timelineVersion: engine.timelineVersion,
            error: error
        )
        recordStep(calls: calls, resolved: resolvedArguments, result: result)
        noteFailure(error)
        let payload = SwarmAgentJSON.encodeToolResult(result)
        return calls.map { ($0.id, payload) }
    }

    private func recordStep(calls: [SwarmBrokerCall], resolved: [JSONValue], result: EditTools.ToolResult) {
        let stepCalls = calls.enumerated().map { index, call in
            stepCall(call, resolved: resolved.indices.contains(index) ? resolved[index] : nil)
        }
        stepRecords.append(
            AgentStep(
                index: 0,
                assistantText: nil,
                calls: stepCalls,
                toolResult: result,
                usage: .zero
            )
        )
    }

    private func stepCall(_ call: SwarmBrokerCall, resolved: JSONValue?) -> AgentStepCall {
        AgentStepCall(
            id: call.id,
            tool: call.name,
            arguments: call.jsonArguments,
            resolvedArguments: resolved
        )
    }

    private func noteFailure(_ error: ToolError) {
        repairFailures += 1
        if repairFailures > request.maxRepairRounds, abortMessage == nil {
            abortMessage = "Stopped after repeated tool failures: \(error.message)"
        }
    }
}

// MARK: - Swarm tool adapter

struct SwarmAgentTool: AnyJSONTool, Sendable {
    let name: String
    let description: String
    let parameters: [ToolParameter]
    let broker: SwarmAgentRunBroker

    func execute(arguments: [String: SendableValue]) async throws -> SendableValue {
        let payload = await broker.takeResult(name: name, arguments: arguments)
        return .string(payload)
    }
}

// MARK: - Batching provider decorator

/// Wraps the real (or injected mock) Swarm provider so that every response
/// carrying tool calls first executes the whole batch through the broker. The
/// tool loop itself stays inside Swarm.
struct SwarmBatchingProvider: InferenceProvider, Sendable {
    let base: any InferenceProvider
    let broker: SwarmAgentRunBroker

    var capabilities: InferenceProviderCapabilities {
        base.capabilities
    }

    var promptTokenCounter: (any PromptTokenCounter)? {
        base.promptTokenCounter
    }

    func generate(messages: [InferenceMessage], options: InferenceOptions) async throws -> String {
        try await base.generate(messages: messages, options: options)
    }

    func stream(messages: [InferenceMessage], options: InferenceOptions) -> AsyncThrowingStream<String, Error> {
        base.stream(messages: messages, options: options)
    }

    func generateWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions
    ) async throws -> InferenceResponse {
        try await generateWithToolCalls(messages: messages, tools: tools, options: options, toolExecutor: nil)
    }

    func generateWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions,
        toolExecutor: ToolCallExecutor?
    ) async throws -> InferenceResponse {
        let response = try await base.generateWithToolCalls(
            messages: messages,
            tools: tools,
            options: options,
            toolExecutor: toolExecutor
        )
        if !response.toolCalls.isEmpty {
            await broker.registerPendingBatch(response.toolCalls)
        }
        return response
    }

    func streamWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions
    ) -> AsyncThrowingStream<InferenceStreamUpdate, Error> {
        streamWithToolCalls(messages: messages, tools: tools, options: options, toolExecutor: nil)
    }

    func streamWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions,
        toolExecutor: ToolCallExecutor?
    ) -> AsyncThrowingStream<InferenceStreamUpdate, Error> {
        let upstream = base.streamWithToolCalls(
            messages: messages,
            tools: tools,
            options: options,
            toolExecutor: toolExecutor
        )
        let broker = broker
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await update in upstream {
                        try Task.checkCancellation()
                        switch update {
                        case let .toolCallsCompleted(calls):
                            // Execute the atomic batch before Swarm observes the
                            // tool calls and starts invoking the adapters.
                            await broker.registerPendingBatch(calls)
                            continuation.yield(update)
                        case let .finishedTurn(response):
                            if !response.toolCalls.isEmpty {
                                await broker.registerPendingBatch(response.toolCalls)
                            }
                            continuation.yield(update)
                        default:
                            continuation.yield(update)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }
}

// MARK: - Scripted provider for in-process tests

/// Mock Swarm `InferenceProvider` that replays scripted assistant turns. Used
/// by `SwarmEditAgent(scriptedSteps:)` for callers that do not import Swarm.
final class SwarmScriptedProvider: InferenceProvider, @unchecked Sendable {
    let capabilities: InferenceProviderCapabilities = [
        .conversationMessages,
        .nativeToolCalling,
        .streamingToolCalls
    ]
    let promptTokenCounter: (any PromptTokenCounter)? = nil

    private let lock = NSLock()
    private var steps: [SwarmAgentScriptedStep]

    init(steps: [SwarmAgentScriptedStep]) {
        self.steps = steps
    }

    private func nextStep() -> SwarmAgentScriptedStep {
        lock.lock()
        defer { lock.unlock() }
        guard !steps.isEmpty else { return SwarmAgentScriptedStep(text: "已完成。") }
        return steps.removeFirst()
    }

    private func response(for step: SwarmAgentScriptedStep) -> InferenceResponse {
        let calls = step.toolCalls.enumerated().map { index, call in
            InferenceResponse.ParsedToolCall(
                id: "scripted-call-\(index)-\(UUID().uuidString.prefix(8))",
                name: call.name,
                arguments: call.arguments.mapValues(SwarmAgentJSON.sendableValue(from:))
            )
        }
        return InferenceResponse(
            content: step.text.isEmpty ? nil : step.text,
            toolCalls: calls,
            finishReason: calls.isEmpty ? .completed : .toolCall,
            usage: TokenUsage(inputTokens: 0, outputTokens: 0)
        )
    }

    func generate(messages: [InferenceMessage], options: InferenceOptions) async throws -> String {
        nextStep().text
    }

    func stream(messages: [InferenceMessage], options: InferenceOptions) -> AsyncThrowingStream<String, Error> {
        let text = nextStep().text
        return AsyncThrowingStream { continuation in
            if !text.isEmpty { continuation.yield(text) }
            continuation.finish()
        }
    }

    func generateWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions
    ) async throws -> InferenceResponse {
        response(for: nextStep())
    }

    func generateWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions,
        toolExecutor: ToolCallExecutor?
    ) async throws -> InferenceResponse {
        response(for: nextStep())
    }

    func streamWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions
    ) -> AsyncThrowingStream<InferenceStreamUpdate, Error> {
        streamWithToolCalls(messages: messages, tools: tools, options: options, toolExecutor: nil)
    }

    func streamWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions,
        toolExecutor: ToolCallExecutor?
    ) -> AsyncThrowingStream<InferenceStreamUpdate, Error> {
        let response = response(for: nextStep())
        return AsyncThrowingStream { continuation in
            if let content = response.content, !content.isEmpty {
                for chunk in Self.chunked(content) {
                    continuation.yield(.outputChunk(chunk))
                }
            }
            if !response.toolCalls.isEmpty {
                continuation.yield(.toolCallsCompleted(response.toolCalls))
            } else {
                continuation.yield(.finishedTurn(response))
            }
            continuation.finish()
        }
    }

    private static func chunked(_ text: String) -> [String] {
        let characters = Array(text)
        guard characters.count > 12 else { return [text] }
        var chunks: [String] = []
        var index = 0
        while index < characters.count {
            let end = min(index + 12, characters.count)
            chunks.append(String(characters[index..<end]))
            index = end
        }
        return chunks
    }
}
