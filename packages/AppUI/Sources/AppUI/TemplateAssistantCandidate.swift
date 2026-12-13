import AutoEdit
import EditTools
import Foundation
import TimelineCore

public struct TemplateAssistantRequest: Sendable {
    public let template: EditTemplateKind
    public let title: String
    public let hostName: String
    public let talkAssetID: AssetID?
    public let musicAssetID: AssetID?
    public let style: EditStyle
    public let pacing: EditPacing
    public let targetSeconds: Double
    public let typewriterTitle: Bool
    public let tagline: String
    public let subtitles: Bool
    public let duckMusic: Bool

    public init(
        template: EditTemplateKind,
        title: String,
        hostName: String,
        talkAssetID: AssetID?,
        musicAssetID: AssetID? = nil,
        style: EditStyle,
        pacing: EditPacing,
        targetSeconds: Double,
        typewriterTitle: Bool = false,
        tagline: String = "",
        subtitles: Bool = true,
        duckMusic: Bool = true
    ) {
        self.template = template
        self.title = title
        self.hostName = hostName
        self.talkAssetID = talkAssetID
        self.musicAssetID = musicAssetID
        self.style = style
        self.pacing = pacing
        self.targetSeconds = targetSeconds
        self.typewriterTitle = typewriterTitle
        self.tagline = tagline
        self.subtitles = subtitles
        self.duckMusic = duckMusic
    }
}

/// A generated first cut from the template engine, waiting for approval.
public struct TemplateAssistantCandidate: Sendable {
    public let plan: TemplatePlan
    public let sequence: Sequence
    public let score: TemplateScore
    public let assets: [AssetID: URL]
    public let durations: [AssetID: RationalTime]
    public let gateFailures: [String]

    public init(
        plan: TemplatePlan,
        sequence: Sequence,
        score: TemplateScore,
        assets: [AssetID: URL],
        durations: [AssetID: RationalTime],
        gateFailures: [String]
    ) {
        self.plan = plan
        self.sequence = sequence
        self.score = score
        self.assets = assets
        self.durations = durations
        self.gateFailures = gateFailures
    }

    public var summary: String {
        String(
            format: "%d 镜 · %.1fs · 覆盖 %.2f · %@",
            plan.speech.count,
            EditTime.seconds(plan.totalDuration),
            score.transcriptCoverage,
            plan.template.displayName
        )
    }
}
