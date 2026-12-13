import CoreGraphics
import CoreText
import EditTools
import Foundation
import TimelineCore

extension TemplateCompiler {
    /// Expands a typewriter title into one clip per visible character. Each
    /// character gets its own track because their destination ranges overlap.
    static func typewriterTracks(
        _ text: TemplateTextClip
    ) throws -> [Track] {
        guard let layout = layout(for: text) else { return [] }
        var tracks: [Track] = []
        var utf16Index = 0
        var visible = 0
        for character in text.content {
            let length = character.utf16.count
            if let track = try layout.track(
                character: character,
                utf16Index: utf16Index,
                visible: visible
            ) {
                tracks.append(track)
                visible += 1
                if visible >= 18 {
                    break
                }
            }
            utf16Index += length
        }
        return tracks
    }

    private struct TypewriterLayout {
        let text: TemplateTextClip
        let line: CTLine
        let width: CGFloat
        let font: CTFont
        let referenceWidth: Double
        let stagger: Double

        func track(
            character: Character,
            utf16Index: Int,
            visible: Int
        ) throws -> Track? {
            guard !character.isWhitespace else { return nil }
            let startOffset = CTLineGetOffsetForStringIndex(
                line,
                utf16Index,
                nil
            )
            let endOffset = CTLineGetOffsetForStringIndex(
                line,
                utf16Index + character.utf16.count,
                nil
            )
            let appear = EditTime.seconds(text.destRange.start)
                + Double(visible) * stagger
            guard let startTime = EditTime.time(seconds: appear),
                  startTime < text.destRange.end else {
                return nil
            }
            let range = try TimeRange(
                start: startTime,
                end: text.destRange.end
            )
            let normalizedX = (
                (startOffset + endOffset) / 2 - width / 2
            ) / referenceWidth
            let charText = TemplateTextClip(
                content: String(character),
                destRange: range,
                role: text.role,
                positionY: text.positionY,
                entrance: .typewriter
            )
            let clip = try makeTextClip(
                content: String(character),
                source: charText,
                positionX: Double(normalizedX)
            )
            return try Track(
                kind: .video,
                name: "文字 · typewriter \(visible)",
                clips: [clip]
            )
        }
    }

    private static func layout(
        for text: TemplateTextClip
    ) -> TypewriterLayout? {
        let referenceHeight = 1080.0
        let referenceWidth = 1920.0
        let fontSize = fontSize(for: text.role) * referenceHeight
        let font = CTFontCreateWithName(
            "PingFangSC-Semibold" as CFString,
            fontSize,
            nil
        )
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text.content, attributes: attributes)
        )
        let width = CGFloat(CTLineGetTypographicBounds(
            line,
            nil,
            nil,
            nil
        ))
        return TypewriterLayout(
            text: text,
            line: line,
            width: width,
            font: font,
            referenceWidth: referenceWidth,
            stagger: 0.055
        )
    }

    static func typewriterFade(
        duration: RationalTime
    ) throws -> ClipAnimation? {
        let seconds = EditTime.seconds(duration)
        guard seconds > 0.05 else { return nil }
        let enter = min(0.18, seconds * 0.5)
        guard let entry = EditTime.time(seconds: enter) else { return nil }
        let track = try TransformTrack(
            property: .opacity,
            keyframes: [
                try TransformKeyframe(time: .zero, value: 0, easing: .easeOut),
                try TransformKeyframe(time: entry, value: 1, easing: .linear)
            ]
        )
        return try ClipAnimation(tracks: [track])
    }

    private static func textRange(
        start: Double,
        end: Double
    ) throws -> TimeRange {
        guard let startTime = EditTime.time(seconds: start),
              let endTime = EditTime.time(seconds: end),
              startTime < endTime else {
            throw NarrativeError.invalidTime
        }
        return try TimeRange(start: startTime, end: endTime)
    }
}
