import EditTools
import Foundation
import TimelineCore

public enum EditTemplateKind: String, CaseIterable, Codable, Hashable, Sendable {
    case review
    case vlog
    case tutorial
    case interview
    case promo

    public var displayName: String {
        switch self {
        case .review: "测评"
        case .vlog: "Vlog"
        case .tutorial: "教程"
        case .interview: "访谈"
        case .promo: "宣传片"
        }
    }

    /// Templates whose structure is driven by a talking-head transcript.
    public var needsNarration: Bool {
        switch self {
        case .review, .tutorial, .interview: true
        case .vlog, .promo: false
        }
    }
}

/// How a visual clip moves. Recipes are deterministic keyframe generators so
/// every result is an ordinary editable clip.
public enum MotionRecipe: String, CaseIterable, Codable, Hashable, Sendable {
    case none
    case pushIn
    case pullOut
    case panLeft
    case panRight
    case kenBurns
}

public enum TextEntrance: String, CaseIterable, Codable, Hashable, Sendable {
    case none
    case fade
    case slideUp
    case slideLeft
    case typewriter
}

public enum TemplateTextRole: String, Codable, Hashable, Sendable {
    case title
    case nameCard
    case outro
    case chapter
    case subtitle
}

public struct TemplateClip: Codable, Hashable, Sendable {
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let kind: ClipSourceKind
    public let motion: MotionRecipe
    public let muted: Bool
    /// Base scale before motion. Images use the aspect-correct fill factor.
    public let baseScale: Double

    public init(
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange,
        kind: ClipSourceKind,
        motion: MotionRecipe,
        muted: Bool,
        baseScale: Double = 1
    ) {
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.kind = kind
        self.motion = motion
        self.muted = muted
        self.baseScale = baseScale
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case sourceRange = "source_range"
        case destRange = "dest_range"
        case kind
        case motion
        case muted
        case baseScale = "base_scale"
    }
}

public struct TemplateTextClip: Codable, Hashable, Sendable {
    public let content: String
    public let destRange: TimeRange
    public let role: TemplateTextRole
    /// Vertical placement as a fraction of render height (positive down).
    /// When `style` is present this always mirrors `style.positionY`.
    public let positionY: Double
    public let entrance: TextEntrance
    /// Optional explicit look. When nil the compiler keeps the legacy
    /// per-role defaults, so existing plans and tests are unchanged.
    public let style: SubtitleStyle?

    public init(
        content: String,
        destRange: TimeRange,
        role: TemplateTextRole,
        positionY: Double,
        entrance: TextEntrance,
        style: SubtitleStyle? = nil
    ) {
        self.content = content
        self.destRange = destRange
        self.role = role
        self.positionY = style?.positionY ?? positionY
        self.entrance = entrance
        self.style = style
    }

    /// Convenience for callers that have a full style; placement comes from
    /// the style so the two can never disagree.
    public init(
        content: String,
        destRange: TimeRange,
        role: TemplateTextRole,
        entrance: TextEntrance,
        style: SubtitleStyle
    ) {
        self.init(
            content: content,
            destRange: destRange,
            role: role,
            positionY: style.positionY,
            entrance: entrance,
            style: style
        )
    }

    private enum CodingKeys: String, CodingKey {
        case content
        case destRange = "dest_range"
        case role
        case positionY = "position_y"
        case entrance
        case style
    }

    /// Plans written before text styles existed have no `style` key; a style
    /// present in newer JSON is authoritative for placement.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedStyle = try container.decodeIfPresent(SubtitleStyle.self, forKey: .style)
        self.content = try container.decode(String.self, forKey: .content)
        self.destRange = try container.decode(TimeRange.self, forKey: .destRange)
        self.role = try container.decode(TemplateTextRole.self, forKey: .role)
        self.entrance = try container.decode(TextEntrance.self, forKey: .entrance)
        self.style = decodedStyle
        let decodedPositionY = try container.decodeIfPresent(Double.self, forKey: .positionY) ?? 0
        self.positionY = decodedStyle?.positionY ?? decodedPositionY
    }
}

public struct TemplatePlan: Codable, Sendable {
    public let title: String
    public let template: EditTemplateKind
    public let speech: [TemplateClip]
    public let overlays: [TemplateClip]
    public let texts: [TemplateTextClip]
    /// Narration subtitles mapped onto destination time. They are ordinary
    /// text clips, so exporting the timeline burns them in.
    public let subtitles: [TemplateTextClip]
    public let musicAssetID: AssetID?
    public let duckMusic: Bool
    public let totalDuration: RationalTime
    public let warnings: [String]
    public let blueprint: EditBlueprint?
    public let musicStructure: MusicStructure?

    public init(
        title: String,
        template: EditTemplateKind,
        speech: [TemplateClip],
        overlays: [TemplateClip],
        texts: [TemplateTextClip],
        subtitles: [TemplateTextClip] = [],
        musicAssetID: AssetID?,
        duckMusic: Bool = false,
        totalDuration: RationalTime,
        warnings: [String],
        blueprint: EditBlueprint? = nil,
        musicStructure: MusicStructure? = nil
    ) {
        self.title = title
        self.template = template
        self.speech = speech
        self.overlays = overlays
        self.texts = texts
        self.subtitles = subtitles
        self.musicAssetID = musicAssetID
        self.duckMusic = duckMusic
        self.totalDuration = totalDuration
        self.warnings = warnings
        self.blueprint = blueprint
        self.musicStructure = musicStructure
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case template
        case speech
        case overlays
        case texts
        case subtitles
        case musicAssetID = "music_asset_id"
        case duckMusic = "duck_music"
        case totalDuration = "total_duration"
        case warnings
        case blueprint
        case musicStructure = "music_structure"
    }

    /// Older reports predate subtitles and ducking, so both are optional.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decode(String.self, forKey: .title)
        self.template = try container.decode(
            EditTemplateKind.self,
            forKey: .template
        )
        self.speech = try container.decode(
            [TemplateClip].self,
            forKey: .speech
        )
        self.overlays = try container.decode(
            [TemplateClip].self,
            forKey: .overlays
        )
        self.texts = try container.decode(
            [TemplateTextClip].self,
            forKey: .texts
        )
        self.subtitles = try container.decodeIfPresent(
            [TemplateTextClip].self,
            forKey: .subtitles
        ) ?? []
        self.musicAssetID = try container.decodeIfPresent(
            AssetID.self,
            forKey: .musicAssetID
        )
        self.duckMusic = try container.decodeIfPresent(
            Bool.self,
            forKey: .duckMusic
        ) ?? false
        self.totalDuration = try container.decode(
            RationalTime.self,
            forKey: .totalDuration
        )
        self.warnings = try container.decode(
            [String].self,
            forKey: .warnings
        )
        self.blueprint = try container.decodeIfPresent(
            EditBlueprint.self,
            forKey: .blueprint
        )
        self.musicStructure = try container.decodeIfPresent(
            MusicStructure.self,
            forKey: .musicStructure
        )
    }
}
