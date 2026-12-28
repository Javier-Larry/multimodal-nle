import EditTools
import Foundation
import Swarm
import TimelineCore

// swiftlint:disable file_length

/// Unified Swarm-backed edit agent for the AI page.
///
/// One instance is one conversation: the instance owns a Swarm `Session`, so
/// repeated `run` calls accumulate history (`"now make it faster"` can rely on
/// the previous edit). Create a new instance (or call `resetConversation()`)
/// to start over. Runs submitted to the same instance are serialized.
public final class SwarmEditAgent: Sendable { // swiftlint:disable:this type_body_length
    private let configuration: SwarmAgentConfiguration
    private let providerFactory: @Sendable (SwarmAgentRequest) throws -> any InferenceProvider
    private let session = InMemorySession()
    private let gate = SwarmRunGate()

    /// Injects a Swarm `InferenceProvider` directly (real custom provider or a
    /// test mock). No key/baseURL validation is applied to this seam.
    public init(
        provider: any InferenceProvider,
        configuration: SwarmAgentConfiguration = .default
    ) {
        self.configuration = configuration
        self.providerFactory = { _ in provider }
    }

    /// Production initializer: every run builds a Swarm OpenAI-compatible
    /// provider from `SwarmAgentRequest.provider` / `apiKey` (DeepSeek).
    public init(configuration: SwarmAgentConfiguration = .default) {
        self.configuration = configuration
        self.providerFactory = { request in try SwarmEditAgent.makeRemoteProvider(for: request) }
    }

    /// Scripted seam for callers that do not import the Swarm module (AppUI
    /// tests). Each run pops the next scripted model turns.
    public init(
        scriptedSteps: [SwarmAgentScriptedStep],
        configuration: SwarmAgentConfiguration = .default
    ) {
        let scripted = SwarmScriptedProvider(steps: scriptedSteps)
        self.configuration = configuration
        self.providerFactory = { _ in scripted }
    }

    /// Runs one user instruction: Swarm drives the model/tool loop, our tool
    /// broker executes each batch atomically on a private project copy, and a
    /// deterministic structural gate certifies the result (with bounded review
    /// rounds). The caller's project is never mutated.
    public func run(
        instruction: String,
        request: SwarmAgentRequest,
        responder: any SwarmAgentResponder
    ) async throws -> SwarmAgentOutcome {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SwarmAgentError.emptyInstruction }
        await gate.acquire()
        do {
            try Task.checkCancellation()
            let outcome = try await execute(instruction: trimmed, request: request, responder: responder)
            await gate.release()
            return outcome
        } catch {
            await gate.release()
            if error is CancellationError { throw SwarmAgentError.cancelled }
            throw error
        }
    }

    /// Clears the conversation session; the next `run` starts fresh.
    public func resetConversation() async {
        try? await session.clearSession()
    }

    // MARK: - Provider construction

    static func makeRemoteProvider(for request: SwarmAgentRequest) throws -> any InferenceProvider {
        let kind = request.provider.kind
        switch kind {
        case .deepseek, .openai, .custom:
            break
        case .local, .ollama, .anthropic, .gemini:
            throw SwarmAgentError.unsupportedProvider(kind)
        }
        let key = request.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw SwarmAgentError.missingAPIKey }
        let configuredBase = request.provider.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseString = configuredBase.isEmpty ? kind.defaultBaseURL : configuredBase
        guard let url = URL(string: baseString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil else {
            throw SwarmAgentError.invalidConfiguration("模型服务地址无效：\(baseString)")
        }
        let configuredModel = request.provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = configuredModel.isEmpty ? kind.defaultModel : configuredModel
        guard !model.isEmpty else {
            throw SwarmAgentError.invalidConfiguration("模型名称为空。")
        }
        let providerConfiguration = OpenAICompatibleProviderConfiguration(
            baseURL: url,
            apiKey: key,
            model: model,
            providerName: kind.cloudKind ?? "openai-compatible"
        )
        return OpenAICompatibleProvider(configuration: providerConfiguration)
    }

    // MARK: - Run

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private func execute(
        instruction: String,
        request: SwarmAgentRequest,
        responder: any SwarmAgentResponder
    ) async throws -> SwarmAgentOutcome {
        guard request.project.sequences.contains(where: { $0.id == request.sequenceID }) else {
            throw SwarmAgentError.unknownSequence(request.sequenceID)
        }
        let provider = try providerFactory(request)
        let runner = AgentHostToolRunner(context: request.hostTools ?? AgentHostToolContext())
        var definitions = ToolCatalog.all.map { AgentToolDefinition(entry: $0) }
        definitions.append(contentsOf: runner.tools)
        definitions.append(SwarmAgentPrompt.askUserDefinition())
        var parametersByName: [String: [ToolParameter]] = [:]
        for definition in definitions {
            parametersByName[definition.name] = SwarmAgentSchema.parameters(from: definition.parameters)
        }
        let broker = SwarmAgentRunBroker(
            request: request,
            responder: responder,
            parametersByName: parametersByName
        )
        let batchingProvider = SwarmBatchingProvider(base: provider, broker: broker)
        let tools: [any AnyJSONTool] = definitions.map { definition in
            SwarmAgentTool(
                name: definition.name,
                description: definition.description,
                parameters: parametersByName[definition.name] ?? [],
                broker: broker
            )
        }
        let systemPrompt = SwarmAgentPrompt.system(
            tools: definitions,
            frameRate: request.frameRate,
            maximumSteps: request.maxSteps,
            hostToolLines: runner.promptLines
        )

        let deadline = Date().addingTimeInterval(configuration.timeoutSeconds)
        var allSteps: [AgentStep] = []
        var usage = AgentUsage.zero
        var toolCalls: [String] = []
        var reviewRounds = 0
        var didReachLimit = false
        var summary = ""
        var compactions = 0
        var savedCharacters = 0
        var prompt = SwarmAgentPrompt.user(
            instruction: instruction,
            project: await broker.currentProject(),
            sequenceID: request.sequenceID,
            timelineVersion: await broker.timelineVersion(),
            assets: request.assets,
            frameRate: request.frameRate
        )

        while true {
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0.05 {
                didReachLimit = true
                if summary.isEmpty { summary = "已停止：本次生成超出时间上限。" }
                break
            }
            await broker.beginSegment()
            let compacted = await compactSessionIfNeeded(
                extraCharacters: prompt.count,
                request: request
            )
            compactions += compacted.compactions
            savedCharacters += compacted.saved
            let maxIterations = min(configuration.maxIterations, request.maxSteps)
            let agentConfiguration = makeAgentConfiguration(
                request: request,
                maxIterations: maxIterations,
                timeoutSeconds: remaining
            )
            let agent: Agent
            do {
                agent = try Agent(
                    tools: tools,
                    instructions: systemPrompt,
                    configuration: agentConfiguration,
                    inferenceProvider: batchingProvider
                )
            } catch {
                throw SwarmAgentError.providerFailure(error.localizedDescription)
            }

            let segment = try await runSegment(
                agent: agent,
                prompt: prompt,
                request: request,
                broker: broker
            )
            usage += segment.usage
            toolCalls.append(contentsOf: segment.toolCalls)
            for step in segment.steps {
                appendStep(step, to: &allSteps)
            }
            let trimmedText = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedText.isEmpty {
                summary = trimmedText
                allSteps.append(
                    AgentStep(
                        index: allSteps.count,
                        assistantText: trimmedText,
                        calls: [],
                        toolResult: nil,
                        usage: segment.usage
                    )
                )
            }
            if let abort = segment.abortMessage {
                summary = abort
                didReachLimit = true
                break
            }
            if segment.didReachLimit {
                didReachLimit = true
                if summary.isEmpty {
                    summary = "Reached the \(request.maxSteps)-turn limit without a final summary."
                }
                break
            }

            // Propose (model) -> Gate: the deterministic evaluator decides
            // whether the result is acceptable, never the model's prose.
            let gate = await evaluateGate(broker: broker, request: request)
            guard !gate.findings.isEmpty, reviewRounds < request.maxReviewRounds else { break }
            reviewRounds += 1
            request.onEvent(.reviewFindings(SwarmAgentPrompt.findingLines(gate.findings)))
            prompt = SwarmAgentPrompt.review(findings: gate.findings)
        }

        // Certify: always re-evaluate the final project copy so `gatePassed`
        // reflects the timeline that is actually returned.
        let finalGate = await evaluateGate(broker: broker, request: request)
        if summary.isEmpty {
            summary = didReachLimit
                ? "Reached the \(request.maxSteps)-turn limit without a final summary."
                : "已完成。"
        }
        return SwarmAgentOutcome(
            project: await broker.currentProject(),
            timelineVersion: await broker.timelineVersion(),
            sequenceID: request.sequenceID,
            summary: summary,
            steps: allSteps,
            findings: finalGate.findings,
            score: finalGate.score,
            gatePassed: finalGate.passed,
            usage: usage,
            toolCalls: toolCalls,
            reviewRounds: reviewRounds,
            didReachLimit: didReachLimit,
            contextCompactions: compactions,
            contextCharactersSaved: savedCharacters
        )
    }

    private struct SegmentResult: Sendable {
        var text = ""
        var usage = AgentUsage.zero
        var steps: [AgentStep] = []
        var toolCalls: [String] = []
        var abortMessage: String?
        var didReachLimit = false
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private func runSegment(
        agent: Agent,
        prompt: String,
        request: SwarmAgentRequest,
        broker: SwarmAgentRunBroker
    ) async throws -> SegmentResult {
        var result = SegmentResult()
        let stream = agent.stream(prompt, session: session, observer: nil)
        var finishedIDs = Set<UUID>()
        do {
            events: for try await event in stream {
                try Task.checkCancellation()
                switch event {
                case let .output(.token(chunk)), let .output(.chunk(chunk)):
                    result.text += chunk
                    request.onEvent(.textDelta(chunk))
                case let .tool(.started(call)):
                    let preview = SwarmAgentJSON.compactString(
                        SwarmAgentJSON.jsonValue(from: call.arguments),
                        limit: 120
                    )
                    request.onEvent(.toolStarted(name: call.toolName, argumentsPreview: preview))
                    // Text streamed before a tool call is narration, not the final answer.
                    result.text = ""
                    // Never stop mid-tool: the matching `.completed`/`.failed`
                    // event must still be consumed so every started call gets
                    // exactly one `.toolFinished` event.
                    continue
                case let .tool(.completed(call, toolResult)):
                    if finishedIDs.insert(call.id).inserted {
                        let finished = Self.finishedSummary(
                            toolName: call.toolName,
                            outcome: SwarmEventBridge.toolOutcome(toolResult)
                        )
                        request.onEvent(
                            .toolFinished(
                                name: call.toolName,
                                succeeded: finished.succeeded,
                                message: finished.message
                            )
                        )
                    }
                    // Only stop after a tool call has completed, so started and
                    // finished events always come in pairs.
                    if let abort = await broker.currentAbortMessage() {
                        result.abortMessage = abort
                        break events
                    }
                case let .tool(.failed(call, error)):
                    if finishedIDs.insert(call.id).inserted {
                        let message = SwarmAgentJSON.truncated(
                            error.localizedDescription,
                            limit: 120
                        )
                        request.onEvent(
                            .toolFinished(name: call.toolName, succeeded: false, message: message)
                        )
                    }
                    if let abort = await broker.currentAbortMessage() {
                        result.abortMessage = abort
                        break events
                    }
                case .lifecycle(.cancelled):
                    throw SwarmAgentError.cancelled
                case let .lifecycle(.completed(agentResult)):
                    if let tokenUsage = agentResult.tokenUsage {
                        result.usage += AgentUsage(
                            promptTokens: tokenUsage.inputTokens,
                            completionTokens: tokenUsage.outputTokens,
                            totalTokens: tokenUsage.totalTokens
                        )
                    }
                default:
                    break
                }
            }
            try Task.checkCancellation()
        } catch let error as SwarmAgentError {
            throw error
        } catch is CancellationError {
            throw SwarmAgentError.cancelled
        } catch let error as AgentError {
            result.didReachLimit = try await handle(agentError: error, broker: broker, into: &result)
        } catch {
            throw SwarmAgentError.providerFailure(error.localizedDescription)
        }
        result.steps = await broker.drainSteps()
        result.toolCalls = await broker.drainToolCalls()
        if let abort = await broker.currentAbortMessage() {
            result.abortMessage = result.abortMessage ?? abort
        }
        return result
    }

    private func handle(
        agentError: AgentError,
        broker: SwarmAgentRunBroker,
        into result: inout SegmentResult
    ) async throws -> Bool {
        switch agentError {
        case .cancelled:
            throw SwarmAgentError.cancelled
        case .maxIterationsExceeded, .toolCallLoopDetected:
            return true
        case let .toolFailure(_, message, _):
            if let abort = await broker.currentAbortMessage() {
                result.abortMessage = abort
                return false
            }
            throw SwarmAgentError.providerFailure(message ?? agentError.localizedDescription)
        default:
            throw SwarmAgentError.providerFailure(agentError.localizedDescription)
        }
    }

    private func appendStep(_ step: AgentStep, to steps: inout [AgentStep]) {
        steps.append(
            AgentStep(
                index: steps.count,
                assistantText: step.assistantText,
                calls: step.calls,
                toolResult: step.toolResult,
                usage: step.usage
            )
        )
    }

    private func makeAgentConfiguration(
        request: SwarmAgentRequest,
        maxIterations: Int,
        timeoutSeconds: TimeInterval
    ) -> AgentConfiguration {
        var config = AgentConfiguration.default
        config.name = "AutoEdit"
        config.maxIterations = max(1, maxIterations)
        config.timeout = .seconds(max(1, Int(timeoutSeconds)))
        config.temperature = request.temperature
        config.maxTokens = request.maxOutputTokens
        config.enableStreaming = configuration.enableStreaming
        // Tool failures are returned to the model as structured text; our own
        // repair budget decides when to stop, so Swarm must not abort on them.
        config.stopOnToolError = false
        config.parallelToolCalls = false
        config.sessionHistoryLimit = configuration.sessionHistoryLimit
        config.maxConsecutiveToolRepeats = max(3, request.maxRepairRounds + 2)
        return config
    }

    private static func finishedSummary(
        toolName: String,
        outcome: SwarmToolOutcome
    ) -> (succeeded: Bool, message: String) {
        guard outcome.succeeded else {
            let message = SwarmAgentJSON.truncated(
                outcome.errorMessage ?? "\(toolName) failed",
                limit: 120
            )
            return (false, message)
        }
        guard let payload = outcome.payload else {
            return (true, "完成")
        }
        let data = Data(payload.utf8)
        // Parse the envelope generically rather than through `ToolResult`: a
        // user denial carries the harness-only `user_denied` code, which is not
        // a `ToolError.Code` case and would fail strict decoding.
        guard let decoded = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return (true, SwarmAgentJSON.truncated(payload, limit: 120))
        }
        let fields = SwarmAgentJSON.object(decoded) ?? [:]
        let isOK = SwarmAgentJSON.bool(fields["ok"]) ?? true
        if isOK {
            let version = Int(SwarmAgentJSON.integer(fields["timeline_version"]) ?? 0)
            let detail = toolName == "get_timeline" ? "已读取时间线" : "完成（v\(version)）"
            return (true, SwarmAgentJSON.truncated(detail, limit: 120))
        }
        let message = SwarmAgentJSON.string(SwarmAgentJSON.object(fields["error"])?["message"])
            ?? "\(toolName) failed"
        return (false, SwarmAgentJSON.truncated(message, limit: 120))
    }

    // MARK: - Deterministic gate

    private struct GateResult: Sendable {
        let findings: [EditFinding]
        let score: EditScore?
        let passed: Bool
    }

    private func evaluateGate(
        broker: SwarmAgentRunBroker,
        request: SwarmAgentRequest
    ) async -> GateResult {
        let project = await broker.currentProject()
        let version = await broker.timelineVersion()
        let sequence = project.sequences.first { $0.id == request.sequenceID }
        let findings = sequence.map {
            StructuralEvaluator.findings(
                sequence: $0,
                aspectRatio: request.aspectRatio,
                frameRate: request.frameRate,
                blueprint: request.blueprint
            )
        } ?? []
        let score = sequence.map {
            StructuralEvaluator.evaluate(
                sequence: $0,
                context: EditScoreContext(
                    style: request.style,
                    pacing: request.pacing,
                    frameRate: request.frameRate,
                    beats: nil,
                    aspectRatio: request.aspectRatio,
                    blueprint: request.blueprint
                )
            )
        }
        // Re-encode and decode: `Project.init(from:)` re-runs the L1 invariant
        // checks (nesting, references, duplicate ids, frame rate), so the
        // returned project is guaranteed to be serializable and valid.
        let projectValid: Bool
        if let data = try? ProjectJSON.encode(project),
           (try? ProjectJSON.decode(data)) != nil {
            projectValid = true
        } else {
            projectValid = false
        }
        let versionValid = version >= request.timelineVersion
        return GateResult(
            findings: findings,
            score: score,
            passed: findings.isEmpty && projectValid && versionValid && sequence != nil
        )
    }

    // MARK: - Session compaction

    private struct CompactionResult: Sendable {
        let compactions: Int
        let saved: Int
    }

    /// Best-effort local compaction of older Swarm session messages when the
    /// transcript would exceed the character budget: old tool payloads become
    /// compact receipts and old assistant prose is head/tail truncated. The
    /// current instruction and the most recent tool results stay verbatim so
    /// the model can still act on fresh ids and errors.
    private func compactSessionIfNeeded(
        extraCharacters: Int,
        request: SwarmAgentRequest
    ) async -> CompactionResult {
        let budget = request.contextCharacterBudget
        guard budget > 0 else { return CompactionResult(compactions: 0, saved: 0) }
        guard let items = try? await session.getItems(limit: nil), !items.isEmpty else {
            return CompactionResult(compactions: 0, saved: 0)
        }
        let total = items.reduce(0) { $0 + $1.content.count }
        guard total + extraCharacters > budget else {
            return CompactionResult(compactions: 0, saved: 0)
        }
        let protectedTail = 8
        let compactCount = max(0, items.count - protectedTail)
        var rewritten: [MemoryMessage] = []
        var saved = 0
        for (index, item) in items.enumerated() {
            guard index < compactCount, let replacement = Self.compactMessage(item) else {
                rewritten.append(item)
                continue
            }
            saved += max(0, item.content.count - replacement.count)
            rewritten.append(
                MemoryMessage(
                    id: item.id,
                    role: item.role,
                    content: replacement,
                    timestamp: item.timestamp,
                    metadata: item.metadata
                )
            )
        }
        guard saved > 0 else { return CompactionResult(compactions: 0, saved: 0) }
        do {
            try await session.clearSession()
            try await session.addItems(rewritten)
            return CompactionResult(compactions: 1, saved: saved)
        } catch {
            return CompactionResult(compactions: 0, saved: 0)
        }
    }

    private static func compactMessage(_ item: MemoryMessage) -> String? {
        switch item.role {
        case .tool:
            guard item.content.count > 600 else { return nil }
            var payloadOK = false
            var version = 0
            var errorMessage: String?
            if let decoded = try? JSONDecoder().decode(EditTools.ToolResult.self, from: Data(item.content.utf8)) {
                payloadOK = decoded.isOK
                version = decoded.timelineVersion
                errorMessage = decoded.error?.message
            }
            var object: [String: JSONValue] = [
                "compressed": .bool(true),
                "ok": .bool(payloadOK),
                "timeline_version": .integer(Int64(version)),
                "original_characters": .integer(Int64(item.content.count)),
                "tool": .string(item.metadata["toolName"] ?? item.metadata["tool_name"] ?? ""),
                "note": .string("Earlier tool result compacted locally. Call get_timeline again if exact details are needed.")
            ]
            if let errorMessage {
                object["error"] = .string(errorMessage)
            }
            return SwarmAgentJSON.encodeJSONValue(.object(object))
        case .assistant:
            // Assistant messages that carry tool-call metadata are left intact:
            // Swarm's transcript replay reconstructs those calls from metadata+
            // content, and truncating them could corrupt the replay pairing.
            let hasToolMetadata = item.metadata.keys.contains { $0.lowercased().contains("tool") }
            guard !hasToolMetadata, item.content.count > 600 else { return nil }
            let head = String(item.content.prefix(240))
            let tail = String(item.content.suffix(120))
            return head + "\n… [older assistant text compacted: \(item.content.count) chars] …\n" + tail
        default:
            return nil
        }
    }
}

/// Serializes runs on one agent instance so concurrent callers cannot
/// interleave Swarm sessions or tool batches.
private actor SwarmRunGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() async {
        if waiters.isEmpty {
            busy = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}
