import EditTools
import Foundation
import TimelineCore

public enum EditTemplateKind: String, CaseIterable, Codable, Hashable, Sendable {
    case review
    case vlog
    case tutorial
    case interview

    public var displayName: String {
        switch self {
        case .review: "测评"
        case .vlog: "Vlog"
        case .tutorial: "教程"
        case .interview: "访谈"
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
    public let positionY: Double
    public let entrance: TextEntrance

    public init(
        content: String,
        destRange: TimeRange,
        role: TemplateTextRole,
        positionY: Double,
        entrance: TextEntrance
    ) {
        self.content = content
        self.destRange = destRange
        self.role = role
        self.positionY = positionY
        self.entrance = entrance
    }

    private enum CodingKeys: String, CodingKey {
        case content
        case destRange = "dest_range"
        case role
        case positionY = "position_y"
        case entrance
    }
}

public struct TemplatePlan: Codable, Sendable {
    public let title: String
    public let template: EditTemplateKind
    public let speech: [TemplateClip]
    public let overlays: [TemplateClip]
    public let texts: [TemplateTextClip]
    public let musicAssetID: AssetID?
    public let totalDuration: RationalTime
    public let warnings: [String]

    public init(
        title: String,
        template: EditTemplateKind,
        speech: [TemplateClip],
        overlays: [TemplateClip],
        texts: [TemplateTextClip],
        musicAssetID: AssetID?,
        totalDuration: RationalTime,
        warnings: [String]
    ) {
        self.title = title
        self.template = template
        self.speech = speech
        self.overlays = overlays
        self.texts = texts
        self.musicAssetID = musicAssetID
        self.totalDuration = totalDuration
        self.warnings = warnings
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case template
        case speech
        case overlays
        case texts
        case musicAssetID = "music_asset_id"
        case totalDuration = "total_duration"
        case warnings
    }
}
