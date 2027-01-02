import Foundation
import TimelineCore

/// Builds validated text clips for planned word captions. The piece already
/// carries its destination range and template; the style only controls text
/// rendering and vertical placement, matching `SubtitleStyle` presets.
public enum WordCaptionClipBuilder {
    public static let defaultTrackName = "逐词字幕"

    /// Builds one text clip with the template animation for its exact duration.
    public static func clip(
        for piece: WordCaptionPiece,
        style: SubtitleStyle = SubtitleStyle(),
        positionX: Double = 0
    ) throws -> Clip {
        let text = try ClipText(
            content: piece.text,
            fontName: style.fontName,
            fontSize: style.fontSize,
            color: style.color,
            alignment: style.alignment,
            strokeWidth: style.strokeWidth,
            strokeColor: style.strokeColor,
            backgroundColor: style.backgroundColor,
            backgroundOpacity: style.backgroundOpacity
        )
        let duration = piece.destRange.duration
        let sourceRange = try TimeRange(start: .zero, end: duration)
        let animation = try piece.template.animation(for: duration)
        return try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            sourceRange: sourceRange,
            destRange: piece.destRange,
            transform: ClipTransform(positionX: positionX, positionY: style.positionY),
            animation: animation
        )
    }

    /// Builds clips in piece order; an empty plan yields an empty track input.
    public static func clips(
        for pieces: [WordCaptionPiece],
        style: SubtitleStyle = SubtitleStyle(),
        positionX: Double = 0
    ) throws -> [Clip] {
        try pieces.map { piece in
            try clip(for: piece, style: style, positionX: positionX)
        }
    }

    /// Builds a video track of text clips ready to insert into a sequence. `Track` rejects
    /// overlaps, so planner invariants are validated by TimelineCore here.
    public static func track(
        for pieces: [WordCaptionPiece],
        name: String = defaultTrackName,
        style: SubtitleStyle = SubtitleStyle(),
        positionX: Double = 0
    ) throws -> Track {
        let clips = try clips(for: pieces, style: style, positionX: positionX)
        return try Track(kind: .video, name: name, clips: clips)
    }
}
