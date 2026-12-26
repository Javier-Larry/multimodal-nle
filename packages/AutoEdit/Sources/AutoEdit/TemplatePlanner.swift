import EditTools
import Foundation
import TimelineCore

public struct TemplateRequest: Sendable {
    public let title: String
    public let template: EditTemplateKind
    public let hostName: String
    public let style: EditStyle
    public let pacing: EditPacing
    public let targetDuration: RationalTime?
    public let musicAssetID: AssetID?
    public let typewriterTitle: Bool
    /// Marketing copy used by the promo template. Empty means the promo only
    /// shows the title and outro.
    public let tagline: String
    public let subtitles: Bool
    public let duckMusic: Bool

    public init(
        title: String,
        template: EditTemplateKind,
        hostName: String = "",
        style: EditStyle = .energetic,
        pacing: EditPacing = .fastCut,
        targetDuration: RationalTime? = nil,
        musicAssetID: AssetID? = nil,
        typewriterTitle: Bool = false,
        tagline: String = "",
        subtitles: Bool = false,
        duckMusic: Bool = true
    ) {
        self.title = title
        self.template = template
        self.hostName = hostName
        self.style = style
        self.pacing = pacing
        self.targetDuration = targetDuration
        self.musicAssetID = musicAssetID
        self.typewriterTitle = typewriterTitle
        self.tagline = tagline
        self.subtitles = subtitles
        self.duckMusic = duckMusic
    }
}

/// Builds a structured first cut for a content template:
/// intro → speech body with contextual visuals → outro, plus text/motion.
public struct TemplatePlanner: Sendable {
    public init() {}

    public func plan(
        request: TemplateRequest,
        analysis: SemanticAnalysis?,
        catalog: MediaCatalog,
        beats: BeatGrid?,
        musicStructure: MusicStructure? = nil,
        search: @escaping (String) throws -> [SemanticMatch]
    ) throws -> TemplatePlan {
        let planned: TemplatePlan
        switch request.template {
        case .review, .tutorial, .interview:
            planned = try reviewPlan(
                request: request,
                analysis: analysis,
                catalog: catalog,
                search: search
            )
        case .vlog:
            planned = try vlogPlan(
                request: request,
                catalog: catalog,
                beats: beats
            )
        case .promo:
            planned = try promoPlan(
                request: request,
                catalog: catalog,
                beats: beats
            )
        }
        let blueprint = BlueprintLibrary.template(
            kind: planned.template,
            speech: planned.speech,
            overlays: planned.overlays,
            totalDuration: planned.totalDuration
        )
        return TemplatePlan(
            title: planned.title,
            template: planned.template,
            speech: planned.speech,
            overlays: planned.overlays,
            texts: planned.texts,
            subtitles: planned.subtitles,
            musicAssetID: planned.musicAssetID,
            duckMusic: planned.duckMusic,
            totalDuration: planned.totalDuration,
            warnings: planned.warnings,
            blueprint: blueprint,
            musicStructure: musicStructure
        )
    }
}
