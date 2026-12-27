import AutoEdit
import EditTools
import Foundation
import TimelineCore

/// One request for a theme-driven cut built from the user's own imported
/// visuals and music. Nothing here searches for or downloads media.
public struct ThemeAssistantRequest: Sendable {
    public let prompt: String
    public let reference: String
    public let style: EditStyle
    public let pacing: EditPacing
    /// `nil` derives the length from the visual material.
    public let targetSeconds: Double?
    public let captions: ThemeCaptionMode
    public let musicAssetID: AssetID?
    public let provider: LLMProviderSettings
    public let apiKey: String?
    public let allowCloud: Bool

    public init(
        prompt: String,
        reference: String = "",
        style: EditStyle = .cinematic,
        pacing: EditPacing = .moderate,
        targetSeconds: Double? = nil,
        captions: ThemeCaptionMode = .auto,
        musicAssetID: AssetID?,
        provider: LLMProviderSettings,
        apiKey: String?,
        allowCloud: Bool = true
    ) {
        self.prompt = prompt
        self.reference = reference
        self.style = style
        self.pacing = pacing
        self.targetSeconds = targetSeconds
        self.captions = captions
        self.musicAssetID = musicAssetID
        self.provider = provider
        self.apiKey = apiKey
        self.allowCloud = allowCloud
    }
}

/// Previewable result of 「主题成片」. It uses only assets already in the
/// project and is applied through the same generated-sequence path as other AI
/// drafts, so it is one undo step and never auto-exports.
public struct ThemeAssistantCandidate: Codable, Sendable {
    public let plan: TemplatePlan
    public let sequence: Sequence
    public let score: TemplateScore
    public let assets: [AssetID: URL]
    public let durations: [AssetID: RationalTime]
    public let gateFailures: [String]
    public let captionsEnabled: Bool
    public let captionCount: Int
    public let musicName: String

    public init(
        plan: TemplatePlan,
        sequence: Sequence,
        score: TemplateScore,
        assets: [AssetID: URL],
        durations: [AssetID: RationalTime],
        gateFailures: [String],
        captionsEnabled: Bool,
        captionCount: Int,
        musicName: String
    ) {
        self.plan = plan
        self.sequence = sequence
        self.score = score
        self.assets = assets
        self.durations = durations
        self.gateFailures = gateFailures
        self.captionsEnabled = captionsEnabled
        self.captionCount = captionCount
        self.musicName = musicName
    }

    public var title: String { plan.title }

    public var summary: String {
        let captions = captionsEnabled
            ? "\(captionCount) 条字幕"
            : "无字幕"
        let music = musicName.isEmpty ? "无配乐" : "配乐 \(musicName)"
        return String(
            format: "%d 镜 · %.1fs · %@ · %@",
            plan.speech.count,
            EditTime.seconds(plan.totalDuration),
            captions,
            music
        )
    }
}
