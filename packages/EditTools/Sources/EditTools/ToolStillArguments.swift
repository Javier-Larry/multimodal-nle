import Foundation
import TimelineCore

public struct TextPatch: Codable, Sendable {
    public let content: String
    public let fontName: String?
    public let fontSize: Double?
    public let color: ColorRGBPatch?
    public let alignment: ClipTextAlignment?
    public let strokeWidth: Double?
    public let strokeColor: ColorRGBPatch?
    public let backgroundColor: ColorRGBPatch?
    public let backgroundOpacity: Double?
    public let gradientEndColor: ColorRGBPatch?
    public let verticalAlignment: ClipTextVerticalAlignment?
    public let backgroundCornerRadius: Double?
    public let backgroundPadding: Double?
    public let shadowColor: ColorRGBPatch?
    public let shadowOpacity: Double?
    public let shadowBlur: Double?
    public let shadowOffsetX: Double?
    public let shadowOffsetY: Double?
    public let lineSpacing: Double?
    public let kerning: Double?
    public let maxWidthFraction: Double?
    public let maxHeightFraction: Double?

    public init(
        content: String,
        fontName: String? = nil,
        fontSize: Double? = nil,
        color: ColorRGBPatch? = nil,
        alignment: ClipTextAlignment? = nil,
        strokeWidth: Double? = nil,
        strokeColor: ColorRGBPatch? = nil,
        backgroundColor: ColorRGBPatch? = nil,
        backgroundOpacity: Double? = nil,
        gradientEndColor: ColorRGBPatch? = nil,
        verticalAlignment: ClipTextVerticalAlignment? = nil,
        backgroundCornerRadius: Double? = nil,
        backgroundPadding: Double? = nil,
        shadowColor: ColorRGBPatch? = nil,
        shadowOpacity: Double? = nil,
        shadowBlur: Double? = nil,
        shadowOffsetX: Double? = nil,
        shadowOffsetY: Double? = nil,
        lineSpacing: Double? = nil,
        kerning: Double? = nil,
        maxWidthFraction: Double? = nil,
        maxHeightFraction: Double? = nil
    ) {
        self.content = content
        self.fontName = fontName
        self.fontSize = fontSize
        self.color = color
        self.alignment = alignment
        self.strokeWidth = strokeWidth
        self.strokeColor = strokeColor
        self.backgroundColor = backgroundColor
        self.backgroundOpacity = backgroundOpacity
        self.gradientEndColor = gradientEndColor
        self.verticalAlignment = verticalAlignment
        self.backgroundCornerRadius = backgroundCornerRadius
        self.backgroundPadding = backgroundPadding
        self.shadowColor = shadowColor
        self.shadowOpacity = shadowOpacity
        self.shadowBlur = shadowBlur
        self.shadowOffsetX = shadowOffsetX
        self.shadowOffsetY = shadowOffsetY
        self.lineSpacing = lineSpacing
        self.kerning = kerning
        self.maxWidthFraction = maxWidthFraction
        self.maxHeightFraction = maxHeightFraction
    }

    private enum CodingKeys: String, CodingKey {
        case content
        case fontName = "font_name"
        case fontSize = "font_size"
        case color
        case alignment
        case strokeWidth = "stroke_width"
        case strokeColor = "stroke_color"
        case backgroundColor = "background_color"
        case backgroundOpacity = "background_opacity"
        case gradientEndColor = "gradient_end_color"
        case verticalAlignment = "vertical_alignment"
        case backgroundCornerRadius = "background_corner_radius"
        case backgroundPadding = "background_padding"
        case shadowColor = "shadow_color"
        case shadowOpacity = "shadow_opacity"
        case shadowBlur = "shadow_blur"
        case shadowOffsetX = "shadow_offset_x"
        case shadowOffsetY = "shadow_offset_y"
        case lineSpacing = "line_spacing"
        case kerning
        case maxWidthFraction = "max_width_fraction"
        case maxHeightFraction = "max_height_fraction"
    }

    public func model() throws -> ClipText {
        guard
            maxWidthFraction.map { $0.isFinite && (0.05...1).contains($0) } ?? true,
            maxHeightFraction.map { $0.isFinite && (0.05...1).contains($0) } ?? true
        else {
            throw TimelineModelError.invalidText
        }
        return try ClipText(
            content: content,
            fontName: fontName,
            fontSize: fontSize ?? 0.1,
            color: try color?.model() ?? .white,
            alignment: alignment ?? .center,
            strokeWidth: strokeWidth ?? 0,
            strokeColor: try strokeColor?.model() ?? .black,
            backgroundColor: try backgroundColor?.model(),
            backgroundOpacity: backgroundOpacity ?? 0.6,
            gradientEndColor: try gradientEndColor?.model(),
            verticalAlignment: verticalAlignment ?? .center,
            backgroundCornerRadius: backgroundCornerRadius ?? 0.25,
            backgroundPadding: backgroundPadding ?? 0.3,
            shadowColor: try shadowColor?.model() ?? .black,
            shadowOpacity: shadowOpacity ?? 0,
            shadowBlur: shadowBlur ?? 0.08,
            shadowOffsetX: shadowOffsetX ?? 0,
            shadowOffsetY: shadowOffsetY ?? -0.04,
            lineSpacing: lineSpacing ?? 0.06,
            kerning: kerning ?? 0,
            maxWidthFraction: maxWidthFraction,
            maxHeightFraction: maxHeightFraction
        )
    }
}

public struct InsertStillClipArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let assetID: AssetID
    public let destination: RationalTime
    public let duration: RationalTime?
    public let clipID: ClipID?

    public init(
        sequenceID: SequenceID,
        trackID: TrackID,
        assetID: AssetID,
        destination: RationalTime,
        duration: RationalTime? = nil,
        clipID: ClipID? = nil
    ) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.assetID = assetID
        self.destination = destination
        self.duration = duration
        self.clipID = clipID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
        case assetID = "asset_id"
        case destination
        case duration
        case clipID = "clip_id"
    }
}

public struct InsertTextClipArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let destination: RationalTime
    public let duration: RationalTime?
    public let text: TextPatch
    public let clipID: ClipID?

    public init(
        sequenceID: SequenceID,
        trackID: TrackID,
        destination: RationalTime,
        duration: RationalTime? = nil,
        text: TextPatch,
        clipID: ClipID? = nil
    ) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.destination = destination
        self.duration = duration
        self.text = text
        self.clipID = clipID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
        case destination
        case duration
        case text
        case clipID = "clip_id"
    }
}

public struct SetClipTextArgs: Codable, Sendable {
    public let clipID: ClipID
    public let text: TextPatch

    public init(clipID: ClipID, text: TextPatch) {
        self.clipID = clipID
        self.text = text
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case text
    }
}
