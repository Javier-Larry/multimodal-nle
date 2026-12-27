import EditTools
import Foundation
import TimelineCore
@testable import AutoEdit

struct AgentProjectFixture {
    let project: Project
    let sequenceID: SequenceID
    let assetID: AssetID
    let firstClipID: ClipID
    let secondClipID: ClipID
}

func agentTime(_ seconds: Double) throws -> RationalTime {
    guard let value = EditTime.time(seconds: seconds, denominator: 30) else {
        throw ToolError(.invalidArgument, "bad time")
    }
    return value
}

func agentRange(_ start: Double, _ end: Double) throws -> TimeRange {
    try TimeRange(start: agentTime(start), end: agentTime(end))
}

func agentRational(_ value: JSONValue?) -> RationalTime? {
    guard case let .object(fields)? = value,
          case let .integer(num)? = fields["num"],
          case let .integer(den)? = fields["den"] else {
        return nil
    }
    return try? RationalTime(num: num, den: den)
}

/// Assembly at 30 fps: one video track with two adjacent four-second clips from
/// the same asset, so a ripple delete has something to close.
func makeAgentProject() throws -> AgentProjectFixture {
    let assetID = AssetID()
    let first = try Clip(
        assetID: assetID,
        sourceRange: agentRange(0, 4),
        destRange: agentRange(0, 4)
    )
    let second = try Clip(
        assetID: assetID,
        sourceRange: agentRange(10, 14),
        destRange: agentRange(4, 8)
    )
    let track = try Track(kind: .video, clips: [first, second])
    let sequence = try Sequence(name: "Main", tracks: [track])
    let project = try Project(frameRate: agentTime(30), sequences: [sequence])
    return AgentProjectFixture(
        project: project,
        sequenceID: sequence.id,
        assetID: assetID,
        firstClipID: first.id,
        secondClipID: second.id
    )
}

func agentRequest(
    _ instruction: String,
    fixture: AgentProjectFixture,
    hostTools: AgentHostToolContext? = nil,
    mode: EditAgentMode = .cut,
    targetClipID: ClipID? = nil,
    contextCharacterBudget: Int = 48_000
) -> EditAgentRequest {
    EditAgentRequest(
        instruction: instruction,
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
        provider: LLMProviderSettings(kind: .custom, model: "scripted"),
        apiKey: "test",
        frameRate: (try? agentTime(30)) ?? .zero,
        mode: mode,
        targetClipID: targetClipID,
        contextCharacterBudget: contextCharacterBudget,
        hostTools: hostTools
    )
}

func scriptedToolCall(
    _ id: String,
    _ tool: String,
    _ arguments: JSONValue
) -> AgentToolCall {
    AgentToolCall(id: id, name: tool, arguments: arguments)
}

func scriptedTurn(
    _ calls: [AgentToolCall],
    text: String? = nil
) -> AgentTurnResult {
    AgentTurnResult(
        message: AgentMessage(role: .assistant, content: text, toolCalls: calls),
        usage: AgentUsage(promptTokens: 10, completionTokens: 2, totalTokens: 12),
        provider: "fake",
        model: "scripted",
        finishReason: calls.isEmpty ? "stop" : "tool_calls"
    )
}

func scriptedFinal(_ text: String) -> AgentTurnResult {
    scriptedTurn([], text: text)
}

final class ScriptedConversation: AgentConversation {
    private var responses: [AgentTurnResult]
    private(set) var requests: [[AgentMessage]] = []
    private(set) var toolNames: [[String]] = []

    init(_ responses: [AgentTurnResult]) {
        self.responses = responses
    }

    func turn(
        messages: [AgentMessage],
        tools: [AgentToolDefinition],
        onDelta: (@Sendable (String) -> Void)?
    ) throws -> AgentTurnResult {
        _ = (tools, onDelta)
        requests.append(messages)
        toolNames.append(tools.map(\.name))
        guard !responses.isEmpty else {
            throw ToolError(.internalError, "no scripted response left")
        }
        return responses.removeFirst()
    }
}

/// Assembly with one long title over one second: enough text to trip the
/// reading-speed rule, so the self-review loop has a real finding to fix.
func makeAgentTextFixture() throws -> AgentProjectFixture {
    let assetID = AssetID()
    let video = try Clip(
        assetID: assetID,
        sourceRange: agentRange(0, 4),
        destRange: agentRange(0, 4)
    )
    let text = try Clip(
        assetID: assetID,
        sourceKind: .text,
        text: ClipText(content: String(repeating: "长", count: 200)),
        sourceRange: agentRange(0, 1),
        destRange: agentRange(4, 5)
    )
    let track = try Track(kind: .video, clips: [video, text])
    let sequence = try Sequence(name: "Titles", tracks: [track])
    let project = try Project(frameRate: agentTime(30), sequences: [sequence])
    return AgentProjectFixture(
        project: project,
        sequenceID: sequence.id,
        assetID: assetID,
        firstClipID: video.id,
        secondClipID: text.id
    )
}
