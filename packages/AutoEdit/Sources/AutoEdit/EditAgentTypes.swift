import EditTools
import Foundation
import TimelineCore

/// `plan` is a read-only proposal pass; `cut` executes the normal typed tools;
/// `onlyCut` is a scoped cut that may touch exactly one target clip.
public enum EditAgentMode: String, Codable, Hashable, Sendable {
    case cut
    case plan
    case onlyCut

    /// The only names the model may call while planning. `get_timeline` is the
    /// pure read tool; `web_search` is a read-only host tool and is only added
    /// when the host context exposes it. Terminal downloads are excluded.
    public static let planToolNames: Set<String> = ["get_timeline", "web_search"]

    /// Mutating tools exposed in Only Cut mode. Every one of these addresses a
    /// single clip by id, so bounding the id bounds every possible edit. Tools
    /// that create/remove clips or tracks, call markers, or split/ripple are
    /// intentionally absent.
    public static let onlyCutToolNames: Set<String> = [
        "get_timeline",
        "trim_clip",
        "slide_clip",
        "slip_clip",
        "set_clip_transform",
        "set_clip_blend_mode",
        "set_clip_transition",
        "set_clip_speed",
        "set_clip_animation",
        "set_clip_audio",
        "set_clip_color",
        "set_clip_lut",
        "set_clip_chroma_key",
        "set_clip_masks",
        "set_clip_text",
        "set_clip_color_curves",
        "set_clip_mask_keyframes",
        "set_clip_secondary_grade"
    ]
}

/// One instruction plus the world it applies to. The harness never mutates the
/// caller's project; it edits a copy held by `ToolEngine`.
public struct EditAgentRequest: Sendable {
    public var instruction: String
    public var project: Project
    public var sequenceID: SequenceID
    public var timelineVersion: Int
    public var assets: [AgentAsset]
    public var provider: LLMProviderSettings
    public var apiKey: String
    public var frameRate: RationalTime
    public var style: EditStyle
    public var pacing: EditPacing
    public var aspectRatio: Double
    public var maxSteps: Int
    public var maxRepairRounds: Int
    public var maxReviewRounds: Int
    public var temperature: Double
    public var maxOutputTokens: Int
    /// Plan mode exposes only read-only tools and never applies a change.
    public var mode: EditAgentMode
    /// Required for `.onlyCut`; every clip-addressing tool call must target it.
    public var targetClipID: ClipID?
    /// Best-effort transcript character budget. Older tool outputs and
    /// assistant prose are compacted locally before the next model turn.
    public var contextCharacterBudget: Int
    /// Optional structural blueprint checked alongside the ordinary findings.
    public var blueprint: EditBlueprint?
    /// Optional network/sandbox host tools (terminal download, web search).
    public var hostTools: AgentHostToolContext?
    public var onDelta: (@Sendable (String) -> Void)?

    public init(
        instruction: String,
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
        maxSteps: Int = 8,
        maxRepairRounds: Int = 2,
        maxReviewRounds: Int = 1,
        temperature: Double = 0.3,
        maxOutputTokens: Int = 1500,
        mode: EditAgentMode = .cut,
        targetClipID: ClipID? = nil,
        contextCharacterBudget: Int = 48_000,
        blueprint: EditBlueprint? = nil,
        hostTools: AgentHostToolContext? = nil,
        onDelta: (@Sendable (String) -> Void)? = nil
    ) {
        self.instruction = instruction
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
        self.maxSteps = maxSteps
        self.maxRepairRounds = maxRepairRounds
        self.maxReviewRounds = maxReviewRounds
        self.temperature = temperature
        self.maxOutputTokens = maxOutputTokens
        self.mode = mode
        self.targetClipID = targetClipID
        self.contextCharacterBudget = max(0, contextCharacterBudget)
        self.blueprint = blueprint
        self.hostTools = hostTools
        self.onDelta = onDelta
    }
}

public struct AgentStepCall: Sendable {
    public let id: String
    public let tool: String
    public let arguments: JSONValue
    public let resolvedArguments: JSONValue?

    public init(
        id: String,
        tool: String,
        arguments: JSONValue,
        resolvedArguments: JSONValue?
    ) {
        self.id = id
        self.tool = tool
        self.arguments = arguments
        self.resolvedArguments = resolvedArguments
    }
}

public struct AgentStep: Sendable {
    public let index: Int
    public let assistantText: String?
    public let calls: [AgentStepCall]
    public let toolResult: ToolResult?
    public let usage: AgentUsage

    public init(
        index: Int,
        assistantText: String?,
        calls: [AgentStepCall],
        toolResult: ToolResult?,
        usage: AgentUsage
    ) {
        self.index = index
        self.assistantText = assistantText
        self.calls = calls
        self.toolResult = toolResult
        self.usage = usage
    }
}

public struct EditAgentOutcome: Sendable {
    public let project: Project
    public let timelineVersion: Int
    public let sequenceID: SequenceID
    public let summary: String
    public let steps: [AgentStep]
    public let usage: AgentUsage
    public let findings: [EditFinding]
    public let score: EditScore?
    public let messages: [AgentMessage]
    public let didReachLimit: Bool
    public let reviewRounds: Int
    public let contextCompactions: Int
    public let contextCharactersSaved: Int

    public init(
        project: Project,
        timelineVersion: Int,
        sequenceID: SequenceID,
        summary: String,
        steps: [AgentStep],
        usage: AgentUsage,
        findings: [EditFinding],
        score: EditScore?,
        messages: [AgentMessage],
        didReachLimit: Bool,
        reviewRounds: Int = 0,
        contextCompactions: Int = 0,
        contextCharactersSaved: Int = 0
    ) {
        self.project = project
        self.timelineVersion = timelineVersion
        self.sequenceID = sequenceID
        self.summary = summary
        self.steps = steps
        self.usage = usage
        self.findings = findings
        self.score = score
        self.messages = messages
        self.didReachLimit = didReachLimit
        self.reviewRounds = reviewRounds
        self.contextCompactions = contextCompactions
        self.contextCharactersSaved = contextCharactersSaved
    }

    /// Deterministic ranking for multiple candidate edits: technical pass
    /// first, then pacing/beat fit, with a penalty per concrete finding.
    public var rank: Double {
        guard let score, score.technicalPass else { return 0 }
        let alignment = score.beatAlignment ?? 0
        let base = 0.5 * score.pacingFit + 0.5 * alignment
        return max(0, base - 0.05 * Double(findings.count))
    }
}

/// Production conversation backed by the sidecar. The API key lives only in
/// this object and in the request; the sidecar never writes it to disk.
public final class CloudAgentConversation: AgentConversation {
    private let client: AgentClient
    private let provider: LLMProviderSettings
    private let apiKey: String
    private let temperature: Double
    private let maxOutputTokens: Int

    public init(
        client: AgentClient,
        provider: LLMProviderSettings,
        apiKey: String,
        temperature: Double = 0.3,
        maxOutputTokens: Int = 1500
    ) {
        self.client = client
        self.provider = provider
        self.apiKey = apiKey
        self.temperature = temperature
        self.maxOutputTokens = maxOutputTokens
    }

    public func turn(
        messages: [AgentMessage],
        tools: [AgentToolDefinition],
        onDelta: (@Sendable (String) -> Void)?
    ) throws -> AgentTurnResult {
        if let onDelta {
            return try client.streamTurn(
                messages: messages,
                tools: tools,
                provider: provider,
                apiKey: apiKey,
                temperature: temperature,
                maxOutputTokens: maxOutputTokens,
                onDelta: onDelta
            )
        }
        return try client.turn(
            messages: messages,
            tools: tools,
            provider: provider,
            apiKey: apiKey,
            temperature: temperature,
            maxOutputTokens: maxOutputTokens
        )
    }
}
