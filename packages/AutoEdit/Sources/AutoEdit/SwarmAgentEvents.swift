import EditTools
import Foundation
import TimelineCore

/// Tuning knobs for the Swarm-backed agent runtime. The provider endpoint, key
/// and model live on ``SwarmAgentRequest`` because they are per-run data; the
/// key is never persisted by this layer.
public struct SwarmAgentConfiguration: Sendable {
    /// Upper bound on Swarm model iterations for one segment (initial run or a
    /// single review round). `SwarmAgentRequest.maxSteps` further caps turns.
    public var maxIterations: Int
    /// Wall-clock budget for one `run` call, including time spent waiting for
    /// the user to answer a question or approve a host tool.
    public var timeoutSeconds: Double
    /// How many recent session messages Swarm loads into each model call.
    public var sessionHistoryLimit: Int
    /// When true, the OpenAI-compatible provider streams text and tool deltas.
    public var enableStreaming: Bool

    public init(
        maxIterations: Int = 32,
        timeoutSeconds: Double = 1800,
        sessionHistoryLimit: Int = 80,
        enableStreaming: Bool = true
    ) {
        self.maxIterations = max(1, maxIterations)
        self.timeoutSeconds = max(1, timeoutSeconds)
        self.sessionHistoryLimit = max(4, sessionHistoryLimit)
        self.enableStreaming = enableStreaming
    }

    public static let `default` = SwarmAgentConfiguration()
}

/// A question the agent wants the user to answer before it can continue.
public struct SwarmAgentQuestion: Sendable, Equatable {
    public let id: String
    public let prompt: String
    public let options: [String]
    public let allowsFreeText: Bool

    public init(
        id: String = UUID().uuidString,
        prompt: String,
        options: [String] = [],
        allowsFreeText: Bool = true
    ) {
        self.id = id
        self.prompt = prompt
        self.options = options
        self.allowsFreeText = allowsFreeText
    }
}

/// A request for explicit user consent before a risky/host tool runs.
public struct SwarmAgentApprovalRequest: Sendable, Equatable {
    public let id: String
    public let toolName: String
    public let summary: String
    public let detail: String

    public init(
        id: String = UUID().uuidString,
        toolName: String,
        summary: String,
        detail: String
    ) {
        self.id = id
        self.toolName = toolName
        self.summary = summary
        self.detail = detail
    }
}

/// Human-in-the-loop bridge. The runtime suspends inside the `ask_user` tool
/// (or before a host tool) until the UI resumes these calls.
public protocol SwarmAgentResponder: Sendable {
    /// Returns the user's answer, or nil when the user declined/cancelled.
    func answer(to question: SwarmAgentQuestion) async -> String?
    /// Returns true only when the user explicitly approved this one request.
    func approve(_ request: SwarmAgentApprovalRequest) async -> Bool
}

/// Events emitted while a Swarm run is in flight. All events are delivered in
/// order on the runtime's execution context; UI hops to the main actor itself.
public enum SwarmAgentEvent: Sendable, Equatable {
    case textDelta(String)
    case toolStarted(name: String, argumentsPreview: String)
    case toolFinished(name: String, succeeded: Bool, message: String)
    case question(SwarmAgentQuestion)
    case approval(SwarmAgentApprovalRequest)
    case reviewFindings([String])
}

/// One instruction plus the world it applies to. The runtime never mutates the
/// caller's project; it edits a copy held by the internal tool engine.
public struct SwarmAgentRequest: Sendable {
    public let project: Project
    public let sequenceID: SequenceID
    public let timelineVersion: Int
    public let assets: [AgentAsset]
    public let provider: LLMProviderSettings
    /// Passed per run and never written to disk. Empty triggers a user-facing
    /// `SwarmAgentError.missingAPIKey`.
    public let apiKey: String
    public let frameRate: RationalTime
    public let style: EditStyle
    public let pacing: EditPacing
    public let aspectRatio: Double
    /// Model-turn budget for the initial instruction; each review round gets a
    /// fresh budget of the same size.
    public let maxSteps: Int
    public let temperature: Double
    public let maxOutputTokens: Int
    /// Consecutive rejected turns tolerated before the run stops.
    public let maxRepairRounds: Int
    /// Deterministic gate review rounds after the agent's own final answer.
    public let maxReviewRounds: Int
    /// Best-effort transcript character budget for local compaction.
    public let contextCharacterBudget: Int
    public let blueprint: EditBlueprint?
    /// When non-nil, exposed host tools (terminal/web_search) require explicit
    /// user approval for every call.
    public let hostTools: AgentHostToolContext?
    public let onEvent: @Sendable (SwarmAgentEvent) -> Void

    public init(
        project: Project,
        sequenceID: SequenceID,
        timelineVersion: Int = 0,
        assets: [AgentAsset],
        provider: LLMProviderSettings,
        apiKey: String,
        frameRate: RationalTime,
        style: EditStyle = .vlog,
        pacing: EditPacing = .moderate,
        aspectRatio: Double = 16.0 / 9.0,
        maxSteps: Int = 12,
        temperature: Double = 0.3,
        maxOutputTokens: Int = 1500,
        maxRepairRounds: Int = 2,
        maxReviewRounds: Int = 1,
        contextCharacterBudget: Int = 48_000,
        blueprint: EditBlueprint? = nil,
        hostTools: AgentHostToolContext? = nil,
        onEvent: @escaping @Sendable (SwarmAgentEvent) -> Void = { _ in }
    ) {
        self.project = project
        self.sequenceID = sequenceID
        self.timelineVersion = timelineVersion
        self.assets = assets
        self.provider = provider
        self.apiKey = apiKey
        self.frameRate = frameRate
        self.style = style
        self.pacing = pacing
        self.aspectRatio = aspectRatio
        self.maxSteps = max(1, maxSteps)
        self.temperature = temperature
        self.maxOutputTokens = max(64, maxOutputTokens)
        self.maxRepairRounds = max(0, maxRepairRounds)
        self.maxReviewRounds = max(0, maxReviewRounds)
        self.contextCharacterBudget = max(0, contextCharacterBudget)
        self.blueprint = blueprint
        self.hostTools = hostTools
        self.onEvent = onEvent
    }
}

/// Deterministic certification of the resulting timeline. `gatePassed` is true
/// only when the structural gate reports no findings and the project copy and
/// timeline version are internally consistent.
public struct SwarmAgentOutcome: Sendable {
    public let project: Project
    public let timelineVersion: Int
    public let sequenceID: SequenceID
    public let summary: String
    public let steps: [AgentStep]
    public let findings: [EditFinding]
    public let score: EditScore?
    public let gatePassed: Bool
    public let usage: AgentUsage
    public let toolCalls: [String]
    public let reviewRounds: Int
    public let didReachLimit: Bool
    public let contextCompactions: Int
    public let contextCharactersSaved: Int

    public init(
        project: Project,
        timelineVersion: Int,
        sequenceID: SequenceID,
        summary: String,
        steps: [AgentStep],
        findings: [EditFinding],
        score: EditScore?,
        gatePassed: Bool,
        usage: AgentUsage,
        toolCalls: [String],
        reviewRounds: Int,
        didReachLimit: Bool,
        contextCompactions: Int,
        contextCharactersSaved: Int
    ) {
        self.project = project
        self.timelineVersion = timelineVersion
        self.sequenceID = sequenceID
        self.summary = summary
        self.steps = steps
        self.findings = findings
        self.score = score
        self.gatePassed = gatePassed
        self.usage = usage
        self.toolCalls = toolCalls
        self.reviewRounds = reviewRounds
        self.didReachLimit = didReachLimit
        self.contextCompactions = contextCompactions
        self.contextCharactersSaved = contextCharactersSaved
    }

    /// Deterministic ranking compatible with `EditAgentOutcome.rank`.
    public var rank: Double {
        guard let score, score.technicalPass else { return 0 }
        let alignment = score.beatAlignment ?? 0
        let base = 0.5 * score.pacingFit + 0.5 * alignment
        return max(0, base - 0.05 * Double(findings.count))
    }
}

/// User-facing failures of the Swarm runtime. `message` is Chinese because the
/// AI page surfaces it directly; callers should not wrap it in generic errors.
public enum SwarmAgentError: Error, LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case unsupportedProvider(LLMProviderKind)
    case emptyInstruction
    case unknownSequence(SequenceID)
    case invalidConfiguration(String)
    case providerFailure(String)
    case cancelled
    case notImplemented

    public var message: String {
        switch self {
        case .missingAPIKey:
            return "未配置 DeepSeek API Key。请先在 AI 设置中填写并验证后重试。"
        case let .unsupportedProvider(kind):
            return "当前模型提供方「\(kind.displayName)」不支持 Swarm 运行时；请使用 DeepSeek。"
        case .emptyInstruction:
            return "请输入剪辑指令后再发送。"
        case let .unknownSequence(id):
            return "找不到目标序列 \(id.description)，请重新选择序列后重试。"
        case let .invalidConfiguration(detail):
            return "Swarm 运行时配置无效：\(detail)"
        case let .providerFailure(detail):
            return detail.isEmpty ? "模型请求失败，请稍后重试。" : "模型请求失败：\(detail)"
        case .cancelled:
            return "已取消本次生成。"
        case .notImplemented:
            return "Swarm 运行时尚未实现。"
        }
    }

    public var errorDescription: String? {
        message
    }
}

/// One scripted assistant turn for `SwarmEditAgent(scriptedSteps:)`, the
/// Swarm-free seam AppUI tests can use without importing the Swarm module.
public struct SwarmAgentScriptedStep: Sendable {
    public var text: String
    public var toolCalls: [SwarmAgentScriptedToolCall]

    public init(text: String = "", toolCalls: [SwarmAgentScriptedToolCall] = []) {
        self.text = text
        self.toolCalls = toolCalls
    }
}

public struct SwarmAgentScriptedToolCall: Sendable {
    public var name: String
    public var arguments: [String: JSONValue]

    public init(name: String, arguments: [String: JSONValue] = [:]) {
        self.name = name
        self.arguments = arguments
    }
}
