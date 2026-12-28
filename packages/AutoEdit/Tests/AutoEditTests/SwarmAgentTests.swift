import EditTools
import Foundation
import Swarm
import Testing
import TimelineCore
@testable import AutoEdit

// swiftlint:disable file_length

// MARK: - Helpers

private func swarmRequest(
    fixture: AgentProjectFixture,
    hostTools: AgentHostToolContext? = nil,
    provider: LLMProviderSettings? = nil,
    apiKey: String = "test-key",
    maxSteps: Int = 8,
    maxRepairRounds: Int = 2,
    maxReviewRounds: Int = 0,
    contextCharacterBudget: Int = 48_000,
    onEvent: @escaping @Sendable (SwarmAgentEvent) -> Void = { _ in }
) -> SwarmAgentRequest {
    SwarmAgentRequest(
        project: fixture.project,
        sequenceID: fixture.sequenceID,
        assets: [
            AgentAsset(
                id: fixture.assetID,
                url: URL(fileURLWithPath: "/tmp/shot.mov"),
                label: "shot.mov",
                durationSeconds: 20
            )
        ],
        provider: provider ?? LLMProviderSettings(kind: .custom, model: "mock-model"),
        apiKey: apiKey,
        frameRate: (try? agentTime(30)) ?? .zero,
        maxSteps: maxSteps,
        maxRepairRounds: maxRepairRounds,
        maxReviewRounds: maxReviewRounds,
        contextCharacterBudget: contextCharacterBudget,
        hostTools: hostTools,
        onEvent: onEvent
    )
}

private func speedArguments(_ clipID: ClipID, num: Int64 = 2, den: Int64 = 1) -> [String: JSONValue] {
    [
        "clip_id": .string(clipID.description),
        "speed": .object(["num": .integer(num), "den": .integer(den)])
    ]
}

private struct FinishedToolCall {
    let name: String
    let succeeded: Bool
    let message: String
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [SwarmAgentEvent] = []

    func append(_ event: SwarmAgentEvent) {
        lock.lock()
        storage.append(event)
        lock.unlock()
    }

    var events: [SwarmAgentEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var textDeltas: [String] {
        events.compactMap { event in
            if case let .textDelta(text) = event { return text }
            return nil
        }
    }

    var started: [(name: String, preview: String)] {
        events.compactMap { event in
            if case let .toolStarted(name, preview) = event { return (name, preview) }
            return nil
        }
    }

    var finished: [FinishedToolCall] {
        events.compactMap { event in
            if case let .toolFinished(name, succeeded, message) = event {
                return FinishedToolCall(name: name, succeeded: succeeded, message: message)
            }
            return nil
        }
    }

    var questions: [SwarmAgentQuestion] {
        events.compactMap { event in
            if case let .question(question) = event { return question }
            return nil
        }
    }

    var approvals: [SwarmAgentApprovalRequest] {
        events.compactMap { event in
            if case let .approval(request) = event { return request }
            return nil
        }
    }

    var reviews: [[String]] {
        events.compactMap { event in
            if case let .reviewFindings(findings) = event { return findings }
            return nil
        }
    }
}

private final class TestResponder: SwarmAgentResponder, @unchecked Sendable {
    private let lock = NSLock()
    private var _questions: [SwarmAgentQuestion] = []
    private var _approvals: [SwarmAgentApprovalRequest] = []
    private let answerValue: String?
    private var approvalQueue: [Bool]

    init(answer: String? = nil, approvals: [Bool] = []) {
        self.answerValue = answer
        self.approvalQueue = approvals
    }

    func answer(to question: SwarmAgentQuestion) async -> String? {
        lock.withLock { _questions.append(question) }
        return answerValue
    }

    func approve(_ request: SwarmAgentApprovalRequest) async -> Bool {
        lock.withLock {
            _approvals.append(request)
            guard !approvalQueue.isEmpty else { return false }
            return approvalQueue.removeFirst()
        }
    }

    var questions: [SwarmAgentQuestion] {
        lock.lock()
        defer { lock.unlock() }
        return _questions
    }

    var approvals: [SwarmAgentApprovalRequest] {
        lock.lock()
        defer { lock.unlock() }
        return _approvals
    }
}

private final class SearchRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ query: AgentWebSearchQuery) {
        lock.lock()
        storage.append(query.query)
        lock.unlock()
    }

    var queries: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// Scripted Swarm `InferenceProvider`: records every conversation request and
/// serves one canned model turn per call (text and/or tool calls).
private final class MockSwarmProvider: InferenceProvider, @unchecked Sendable {
    struct Turn {
        var text: String
        var calls: [InferenceResponse.ParsedToolCall]

        init(text: String = "", calls: [InferenceResponse.ParsedToolCall] = []) {
            self.text = text
            self.calls = calls
        }
    }

    let capabilities: InferenceProviderCapabilities = [
        .conversationMessages,
        .nativeToolCalling,
        .streamingToolCalls
    ]
    let promptTokenCounter: (any PromptTokenCounter)? = nil

    private let lock = NSLock()
    private var turns: [Turn]
    private var _requests: [[InferenceMessage]] = []
    private var _toolNames: [[String]] = []

    init(turns: [Turn]) {
        self.turns = turns
    }

    static func call(
        _ name: String,
        _ arguments: [String: JSONValue] = [:],
        id: String? = nil
    ) -> InferenceResponse.ParsedToolCall {
        InferenceResponse.ParsedToolCall(
            id: id ?? "call-\(UUID().uuidString.prefix(8))",
            name: name,
            arguments: arguments.mapValues(SwarmAgentJSON.sendableValue(from:))
        )
    }

    private func dequeue(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions
    ) -> Turn {
        lock.lock()
        defer { lock.unlock() }
        _requests.append(messages)
        _toolNames.append(tools.map(\.name))
        guard !turns.isEmpty else { return Turn(text: "已完成。") }
        return turns.removeFirst()
    }

    private func response(for turn: Turn) -> InferenceResponse {
        InferenceResponse(
            content: turn.text.isEmpty ? nil : turn.text,
            toolCalls: turn.calls,
            finishReason: turn.calls.isEmpty ? .completed : .toolCall,
            usage: TokenUsage(inputTokens: 10, outputTokens: 2)
        )
    }

    func generate(messages: [InferenceMessage], options: InferenceOptions) async throws -> String {
        dequeue(messages: messages, tools: [], options: options).text
    }

    func generateWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions
    ) async throws -> InferenceResponse {
        response(for: dequeue(messages: messages, tools: tools, options: options))
    }

    func generateWithToolCalls(
        messages: [InferenceMessage],
        tools: [ToolSchema],
        options: InferenceOptions,
        toolExecutor: ToolCallExecutor?
    ) async throws -> InferenceResponse {
        response(for: dequeue(messages: messages, tools: tools, options: options))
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
        let turn = dequeue(messages: messages, tools: tools, options: options)
        let reply = response(for: turn)
        return AsyncThrowingStream { continuation in
            if let content = reply.content, !content.isEmpty {
                continuation.yield(.outputChunk(content))
            }
            continuation.yield(.usage(TokenUsage(inputTokens: 10, outputTokens: 2)))
            if !reply.toolCalls.isEmpty {
                continuation.yield(.toolCallsCompleted(reply.toolCalls))
            } else {
                continuation.yield(.finishedTurn(reply))
            }
            continuation.finish()
        }
    }

    var requests: [[InferenceMessage]] {
        lock.lock()
        defer { lock.unlock() }
        return _requests
    }

    func toolNames(at index: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return _toolNames.indices.contains(index) ? _toolNames[index] : []
    }

    func transcript(at index: Int) -> String {
        let all = requests
        guard all.indices.contains(index) else { return "" }
        return Self.text(of: all[index])
    }

    private static func text(of messages: [InferenceMessage]) -> String {
        messages.map { message in
            switch message.body {
            case let .system(content):
                return "[system] \(content)"
            case let .user(content):
                return "[user] \(content)"
            case let .assistant(content, toolCalls):
                let names = toolCalls.map(\.name).joined(separator: ",")
                return "[assistant] \(content) calls=[\(names)]"
            case let .tool(name, content, _):
                return "[tool \(name)] \(content)"
            }
        }
        .joined(separator: "\n")
    }
}

private func expectSwarmError(
    _ expected: SwarmAgentError,
    _ operation: () async throws -> Void
) async {
    do {
        try await operation()
        Issue.record("Expected \(expected) but the call succeeded")
    } catch let error as SwarmAgentError {
        #expect(error == expected)
        #expect(!error.message.isEmpty)
        #expect(error.errorDescription == error.message)
    } catch {
        Issue.record("Expected SwarmAgentError.\(expected) but got \(error)")
    }
}

// MARK: - Tests

@Suite("Swarm edit agent runtime")
// swiftlint:disable:next type_body_length
struct SwarmAgentTests {
    @Test("scripted timeline tool edits the project, streams text and runs the gate")
    func appliesTimelineTool() async throws {
        let fixture = try makeAgentProject()
        let events = EventLog()
        let steps: [SwarmAgentScriptedStep] = [
            SwarmAgentScriptedStep(
                text: "好的，正在加速第一段。",
                toolCalls: [
                    SwarmAgentScriptedToolCall(
                        name: "set_clip_speed",
                        arguments: speedArguments(fixture.firstClipID)
                    )
                ]
            ),
            SwarmAgentScriptedStep(text: "已将第一个片段加速到 2 倍。")
        ]
        let agent = SwarmEditAgent(scriptedSteps: steps)
        let request = swarmRequest(fixture: fixture, onEvent: { events.append($0) })
        let outcome = try await agent.run(
            instruction: "把第一段加速到两倍",
            request: request,
            responder: TestResponder()
        )

        let sequence = try #require(outcome.project.sequences.first { $0.id == fixture.sequenceID })
        let clips = sequence.tracks[0].clips
        #expect(clips.count == 2)
        #expect(clips[0].destRange == (try agentRange(0, 2)))
        #expect(clips[1].destRange == (try agentRange(4, 8)))
        // The caller's project is a value snapshot and is never mutated.
        let original = try #require(fixture.project.sequences.first { $0.id == fixture.sequenceID })
        #expect(original.tracks[0].clips[0].destRange == (try agentRange(0, 4)))
        #expect(outcome.timelineVersion == 1)
        #expect(outcome.toolCalls == ["set_clip_speed"])
        #expect(outcome.summary == "已将第一个片段加速到 2 倍。")
        #expect(outcome.score != nil)
        #expect(outcome.reviewRounds == 0)
        #expect(!outcome.didReachLimit)
        #expect(outcome.gatePassed == outcome.findings.isEmpty)

        let text = events.textDeltas.joined()
        #expect(text.contains("正在加速第一段"))
        #expect(text.contains("已将第一个片段加速到 2 倍"))
        let started = events.started.first { $0.name == "set_clip_speed" }
        #expect(started != nil)
        #expect(started?.preview.contains("clip_id") == true)
        #expect(started?.preview.contains("\n") == false)
        #expect((started?.preview.count ?? 0) <= 120)
        let finished = events.finished.first { $0.name == "set_clip_speed" }
        #expect(finished?.succeeded == true)
        #expect((finished?.message.count ?? 0) <= 120)
    }

    @Test("ask_user suspends the Swarm tool turn and resumes with the user's answer")
    func askUserRoundTrip() async throws {
        let fixture = try makeAgentProject()
        let events = EventLog()
        let provider = MockSwarmProvider(turns: [
            MockSwarmProvider.Turn(calls: [
                MockSwarmProvider.call("ask_user", [
                    "prompt": .string("你想要什么风格？"),
                    "options": .array([.string("vlog"), .string("教程")]),
                    "allows_free_text": .bool(true)
                ])
            ]),
            MockSwarmProvider.Turn(text: "明白，按 vlog 风格处理。")
        ])
        let responder = TestResponder(answer: "vlog")
        let agent = SwarmEditAgent(provider: provider, configuration: .default)
        let request = swarmRequest(fixture: fixture, onEvent: { events.append($0) })
        let outcome = try await agent.run(
            instruction: "帮我剪辑",
            request: request,
            responder: responder
        )

        #expect(outcome.summary == "明白，按 vlog 风格处理。")
        #expect(outcome.toolCalls == ["ask_user"])
        #expect(outcome.timelineVersion == 0)
        #expect(outcome.steps.contains { $0.calls.contains { $0.tool == "ask_user" } })
        let question = try #require(responder.questions.first)
        #expect(question.prompt == "你想要什么风格？")
        #expect(question.options == ["vlog", "教程"])
        #expect(question.allowsFreeText)
        #expect(responder.questions.count == 1)
        #expect(events.questions.count == 1)
        #expect(events.questions.first?.prompt == "你想要什么风格？")
        #expect(events.started.contains { $0.name == "ask_user" })
        #expect(events.finished.contains { $0.name == "ask_user" && $0.succeeded })

        // The second model turn receives the tool result carrying the answer.
        #expect(provider.requests.count == 2)
        let secondTurn = provider.transcript(at: 1)
        #expect(secondTurn.contains("ask_user"))
        #expect(secondTurn.contains("\"answer\":\"vlog\""))
        let exposed = provider.toolNames(at: 0)
        #expect(exposed.contains("ask_user"))
        #expect(exposed.contains("set_clip_speed"))
        #expect(exposed.contains("get_timeline"))
    }

    @Test("host tools require approval: denial skips execution, approval runs it")
    func hostToolApproval() async throws {
        let fixture = try makeAgentProject()
        let events = EventLog()
        let recorder = SearchRecorder()
        let host = AgentHostToolContext(
            allowNetwork: true,
            webSearch: { query in
                recorder.append(query)
                return AgentWebSearchResult(query: query.query, results: [])
            }
        )
        let searchArgs: [String: JSONValue] = ["query": .string("城市夜跑 运镜技巧")]
        let provider = MockSwarmProvider(turns: [
            MockSwarmProvider.Turn(calls: [
                MockSwarmProvider.call("web_search", searchArgs, id: "search-1")
            ]),
            MockSwarmProvider.Turn(calls: [
                MockSwarmProvider.call("web_search", searchArgs, id: "search-2")
            ]),
            MockSwarmProvider.Turn(text: "已完成搜索。")
        ])
        let responder = TestResponder(approvals: [false, true])
        let agent = SwarmEditAgent(provider: provider, configuration: .default)
        let request = swarmRequest(
            fixture: fixture,
            hostTools: host,
            maxRepairRounds: 0,
            onEvent: { events.append($0) }
        )
        let outcome = try await agent.run(
            instruction: "搜索一下运镜技巧",
            request: request,
            responder: responder
        )

        #expect(outcome.timelineVersion == 0)
        #expect(outcome.toolCalls == ["web_search", "web_search"])
        #expect(outcome.didReachLimit == false)
        #expect(recorder.queries == ["城市夜跑 运镜技巧"])
        #expect(responder.approvals.count == 2)
        #expect(responder.approvals.allSatisfy { $0.toolName == "web_search" })
        #expect(responder.approvals.allSatisfy { !$0.summary.isEmpty })
        #expect(events.approvals.map(\.toolName) == ["web_search", "web_search"])
        let finished = events.finished.filter { $0.name == "web_search" }
        #expect(finished.map(\.succeeded) == [false, true])
        // Denial is returned to the model as a structured, explicit error.
        #expect(provider.requests.count == 3)
        let secondTurn = provider.transcript(at: 1)
        #expect(secondTurn.contains("user_denied"))
        let thirdTurn = provider.transcript(at: 2)
        #expect(thirdTurn.contains("user_denied"))
        #expect(thirdTurn.contains("用户拒绝了本次 web_search 调用"))
        #expect(outcome.project == fixture.project)
    }

    @Test("invalid tool arguments go back to the model as structured errors and the project stays untouched")
    func invalidArgumentsReturnStructuredError() async throws {
        let fixture = try makeAgentProject()
        let events = EventLog()
        let badArgs: [String: JSONValue] = [
            "clip_id": .string("not-a-real-cue"),
            "speed": .object(["num": .integer(2), "den": .integer(1)])
        ]
        let provider = MockSwarmProvider(turns: [
            MockSwarmProvider.Turn(calls: [MockSwarmProvider.call("set_clip_speed", badArgs)]),
            MockSwarmProvider.Turn(calls: [
                MockSwarmProvider.call("set_clip_speed", speedArguments(fixture.firstClipID))
            ]),
            MockSwarmProvider.Turn(text: "修好了：已把第一段加速到 2 倍。")
        ])
        let agent = SwarmEditAgent(provider: provider, configuration: .default)
        let request = swarmRequest(fixture: fixture, maxRepairRounds: 2, onEvent: { events.append($0) })
        let outcome = try await agent.run(
            instruction: "把第一段加速到两倍",
            request: request,
            responder: TestResponder()
        )

        #expect(outcome.toolCalls == ["set_clip_speed", "set_clip_speed"])
        #expect(outcome.timelineVersion == 1)
        #expect(outcome.didReachLimit == false)
        #expect(provider.requests.count == 3)
        let secondTurn = provider.transcript(at: 1)
        #expect(secondTurn.contains("\"ok\":false"))
        #expect(secondTurn.contains("\"error\""))
        #expect(secondTurn.contains("invalid_argument") || secondTurn.contains("not_found"))
        let finished = events.finished.filter { $0.name == "set_clip_speed" }
        #expect(finished.map(\.succeeded) == [false, true])
        let sequence = try #require(outcome.project.sequences.first { $0.id == fixture.sequenceID })
        #expect(sequence.tracks[0].clips[0].destRange == (try agentRange(0, 2)))
    }

    @Test("repeated rejected turns stop at the repair budget with the project untouched")
    func repeatedToolFailuresStopBounded() async throws {
        let fixture = try makeAgentProject()
        let events = EventLog()
        let badArgs: [String: JSONValue] = [
            "clip_id": .string("not-a-real-cue"),
            "speed": .object(["num": .integer(2), "den": .integer(1)])
        ]
        let provider = MockSwarmProvider(turns: [
            MockSwarmProvider.Turn(calls: [MockSwarmProvider.call("set_clip_speed", badArgs)]),
            MockSwarmProvider.Turn(calls: [MockSwarmProvider.call("set_clip_speed", badArgs)]),
            MockSwarmProvider.Turn(text: "这段文字不应被当作最终结果。")
        ])
        let agent = SwarmEditAgent(provider: provider, configuration: .default)
        let request = swarmRequest(fixture: fixture, maxRepairRounds: 1, onEvent: { events.append($0) })
        let outcome = try await agent.run(
            instruction: "把第一段加速到两倍",
            request: request,
            responder: TestResponder()
        )

        #expect(provider.requests.count == 2)
        #expect(outcome.didReachLimit)
        #expect(outcome.summary.contains("Stopped after repeated tool failures"))
        #expect(outcome.timelineVersion == 0)
        #expect(outcome.project == fixture.project)
        let finished = events.finished.filter { $0.name == "set_clip_speed" }
        #expect(finished.map(\.succeeded) == [false, false])
    }

    @Test("missing key, unsupported provider and empty instruction throw user-facing errors")
    func configurationErrors() async throws {
        let fixture = try makeAgentProject()
        let agent = SwarmEditAgent()
        let responder = TestResponder()

        let missingKey = swarmRequest(
            fixture: fixture,
            provider: LLMProviderSettings(kind: .deepseek, model: "deepseek-chat"),
            apiKey: "   "
        )
        await expectSwarmError(.missingAPIKey) {
            _ = try await agent.run(instruction: "剪一下", request: missingKey, responder: responder)
        }
        let ollama = swarmRequest(
            fixture: fixture,
            provider: LLMProviderSettings(kind: .ollama, model: "llama3"),
            apiKey: "test-key"
        )
        await expectSwarmError(.unsupportedProvider(.ollama)) {
            _ = try await agent.run(instruction: "剪一下", request: ollama, responder: responder)
        }
        let local = swarmRequest(
            fixture: fixture,
            provider: LLMProviderSettings(kind: .local, model: "local"),
            apiKey: "test-key"
        )
        await expectSwarmError(.unsupportedProvider(.local)) {
            _ = try await agent.run(instruction: "剪一下", request: local, responder: responder)
        }
        let valid = swarmRequest(fixture: fixture)
        await expectSwarmError(.emptyInstruction) {
            _ = try await agent.run(instruction: "  \n ", request: valid, responder: responder)
        }
        do {
            _ = try await agent.run(instruction: "剪一下", request: missingKey, responder: responder)
        } catch let error as SwarmAgentError {
            #expect(error.message.contains("API Key"))
        }
    }

    @Test("deterministic gate findings trigger one bounded review round and can clear")
    func reviewRoundClearsFindings() async throws {
        let fixture = try makeAgentTextFixture()
        let events = EventLog()
        let fixArgs: [String: JSONValue] = [
            "clip_id": .string(fixture.secondClipID.description),
            "text": .object(["content": .string("短标题")])
        ]
        let provider = MockSwarmProvider(turns: [
            MockSwarmProvider.Turn(text: "Done."),
            MockSwarmProvider.Turn(calls: [MockSwarmProvider.call("set_clip_text", fixArgs)]),
            MockSwarmProvider.Turn(text: "Shortened the title.")
        ])
        let agent = SwarmEditAgent(provider: provider, configuration: .default)
        let request = swarmRequest(fixture: fixture, maxReviewRounds: 1, onEvent: { events.append($0) })
        let outcome = try await agent.run(
            instruction: "加一个标题",
            request: request,
            responder: TestResponder()
        )

        #expect(outcome.reviewRounds == 1)
        #expect(outcome.findings.isEmpty)
        #expect(outcome.gatePassed)
        #expect(outcome.summary == "Shortened the title.")
        #expect(outcome.toolCalls == ["set_clip_text"])
        #expect(provider.requests.count == 3)
        #expect(events.reviews.count == 1)
        #expect(events.reviews.first?.joined().contains("text_reading_speed") == true)
        let reviewTurn = provider.transcript(at: 1)
        #expect(reviewTurn.contains("text_reading_speed"))
        #expect(reviewTurn.contains("deterministic review"))
    }

    @Test("gatePassed stays false when the review round cannot clear findings")
    func boundedReviewKeepsFindings() async throws {
        let fixture = try makeAgentTextFixture()
        let events = EventLog()
        let provider = MockSwarmProvider(turns: [
            MockSwarmProvider.Turn(text: "Done."),
            MockSwarmProvider.Turn(text: "I cannot fix that."),
            MockSwarmProvider.Turn(text: "This turn should never be requested.")
        ])
        let agent = SwarmEditAgent(provider: provider, configuration: .default)
        let request = swarmRequest(fixture: fixture, maxReviewRounds: 1, onEvent: { events.append($0) })
        let outcome = try await agent.run(
            instruction: "加一个标题",
            request: request,
            responder: TestResponder()
        )

        #expect(outcome.reviewRounds == 1)
        #expect(!outcome.findings.isEmpty)
        #expect(outcome.findings.contains { $0.code.rawValue == "text_reading_speed" })
        #expect(!outcome.gatePassed)
        #expect(outcome.summary == "I cannot fix that.")
        #expect(provider.requests.count == 2)
        #expect(events.reviews.count == 1)
    }
}
