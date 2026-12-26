import AutoEdit
import EditTools
import Foundation
import TimelineCore

/// A generated cut waiting for the user's approval. Nothing is written to the
/// project until `applyAssistantCandidate` is called, which is one undo step.
public struct AssistantCandidate: Sendable {
    public let plan: EditPlan
    public let sequence: Sequence
    public let score: EditScore
    public let assets: [AssetID: URL]
    public let durations: [AssetID: RationalTime]
    public let provider: String
    public let model: String
    public let storyboardFrames: Int
    public let gateFailures: [String]

    public init(
        plan: EditPlan,
        sequence: Sequence,
        score: EditScore,
        assets: [AssetID: URL],
        durations: [AssetID: RationalTime],
        provider: String,
        model: String,
        storyboardFrames: Int,
        gateFailures: [String]
    ) {
        self.plan = plan
        self.sequence = sequence
        self.score = score
        self.assets = assets
        self.durations = durations
        self.provider = provider
        self.model = model
        self.storyboardFrames = storyboardFrames
        self.gateFailures = gateFailures
    }

    public var summary: String {
        String(
            format: "%d 镜 · %.1fs · 节奏 %.2f",
            score.shotCount,
            EditTime.seconds(plan.targetDuration),
            score.pacingFit
        )
    }
}

public struct AssistantRequest: Sendable {
    public let theme: String
    public let style: EditStyle
    public let pacing: EditPacing
    public let targetSeconds: Double
    public let provider: LLMProviderSettings
    public let apiKey: String?
    /// Explicit user consent for any non-local provider. Local and loopback
    /// Ollama calls remain available without it.
    public let allowCloud: Bool

    public init(
        theme: String,
        style: EditStyle,
        pacing: EditPacing,
        targetSeconds: Double,
        provider: LLMProviderSettings,
        apiKey: String?,
        allowCloud: Bool = true
    ) {
        self.theme = theme
        self.style = style
        self.pacing = pacing
        self.targetSeconds = targetSeconds
        self.provider = provider
        self.apiKey = apiKey
        self.allowCloud = allowCloud
    }
}

public struct AssistantChatMessage: Identifiable, Hashable, Sendable {
    public enum Role: String, Hashable, Sendable {
        case user
        case assistant
    }

    public let id: UUID
    public let role: Role
    public let text: String

    public init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}
