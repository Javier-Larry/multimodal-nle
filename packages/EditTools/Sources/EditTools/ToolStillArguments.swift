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

    public init(
        content: String,
        fontName: String? = nil,
        fontSize: Double? = nil,
        color: ColorRGBPatch? = nil,
        alignment: ClipTextAlignment? = nil,
        strokeWidth: Double? = nil,
        strokeColor: ColorRGBPatch? = nil,
        backgroundColor: ColorRGBPatch? = nil,
        backgroundOpacity: Double? = nil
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
    }

    public func model() throws -> ClipText {
        try ClipText(
            content: content,
            fontName: fontName,
            fontSize: fontSize ?? 0.1,
            color: try color?.model() ?? .white,
            alignment: alignment ?? .center,
            strokeWidth: strokeWidth ?? 0,
            strokeColor: try strokeColor?.model() ?? .black,
            backgroundColor: try backgroundColor?.model(),
            backgroundOpacity: backgroundOpacity ?? 0.6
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
