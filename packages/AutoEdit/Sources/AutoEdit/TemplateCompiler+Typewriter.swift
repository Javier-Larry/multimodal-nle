import CoreGraphics
import CoreText
import EditTools
import Foundation
import TimelineCore

extension TemplateCompiler {
    /// Expands a typewriter title into one clip per visible character. Each
    /// character gets its own track because their destination ranges overlap.
    /// Explicit line breaks are supported; the cap keeps the track count sane.
    static func typewriterTracks(
        _ text: TemplateTextClip
    ) throws -> [Track] {
        guard let layout = layout(for: text) else { return [] }
        var tracks: [Track] = []
        var utf16Index = 0
        var visible = 0
        for character in text.content {
            let length = character.utf16.count
            defer { utf16Index += length }
            guard character != "\n" else { continue }
            if let track = try layout.track(
                character: character,
                utf16Index: utf16Index,
                visible: visible
            ) {
                tracks.append(track)
                visible += 1
                if visible >= layout.capacity {
                    break
                }
            }
        }
        return tracks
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
                try TransformKeyframe(
                    time: .zero,
                    value: 0,
                    easing: .easeOut
                ),
                try TransformKeyframe(
                    time: entry,
                    value: 1,
                    easing: .linear
                )
            ]
        )
        return try ClipAnimation(tracks: [track])
    }

    private struct TypewriterLine {
        let line: CTLine
        let width: CGFloat
        let startUTF16: Int
        let lengthUTF16: Int
    }

    private struct TypewriterLayout {
        let text: TemplateTextClip
        let lines: [TypewriterLine]
        let referenceWidth: Double
        let stagger: Double
        let lineSpacing: Double
        let capacity: Int

        func line(
            containing utf16Index: Int
        ) -> (TypewriterLine, Int)? {
            for line in lines {
                let end = line.startUTF16 + line.lengthUTF16
                if utf16Index >= line.startUTF16, utf16Index <= end {
                    return (line, utf16Index - line.startUTF16)
                }
            }
            return nil
        }

        private func centerX(
            line: TypewriterLine,
            offset: Int,
            character: Character
        ) -> Double {
            let startOffset = CTLineGetOffsetForStringIndex(
                line.line,
                offset,
                nil
            )
            let endOffset = CTLineGetOffsetForStringIndex(
                line.line,
                offset + character.utf16.count,
                nil
            )
            return ((startOffset + endOffset) / 2 - line.width / 2)
                / referenceWidth
        }

        // swiftlint:disable:next function_body_length
        func track(
            character: Character,
            utf16Index: Int,
            visible: Int
        ) throws -> Track? {
            guard !character.isWhitespace,
                  let (line, offset) = line(containing: utf16Index)
            else {
                return nil
            }
            let normalizedX = centerX(
                line: line,
                offset: offset,
                character: character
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
            let lineIndex = lines.firstIndex {
                $0.startUTF16 == line.startUTF16
            } ?? 0
            let centerOffset = (Double(lines.count) - 1) / 2
            let baseY = text.style?.positionY ?? text.positionY
            let positionY = baseY
                + (centerOffset - Double(lineIndex)) * lineSpacing
            // Each character keeps the text's style but shifts to its own
            // line offset; a style's positionY is authoritative in the
            // compiler, so mirror the computed placement into the copy.
            let charStyle: SubtitleStyle? = text.style.map { style in
                SubtitleStyle(
                    fontName: style.fontName,
                    fontSize: style.fontSize,
                    color: style.color,
                    alignment: style.alignment,
                    strokeWidth: style.strokeWidth,
                    strokeColor: style.strokeColor,
                    backgroundColor: style.backgroundColor,
                    backgroundOpacity: style.backgroundOpacity,
                    positionY: positionY
                )
            }
            let charText = TemplateTextClip(
                content: String(character),
                destRange: range,
                role: text.role,
                positionY: positionY,
                entrance: .typewriter,
                style: charStyle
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

    private static func makeLine(
        _ value: String,
        start: Int,
        attributes: [NSAttributedString.Key: Any]
    ) -> TypewriterLine {
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: value, attributes: attributes)
        )
        let width = CGFloat(CTLineGetTypographicBounds(
            line,
            nil,
            nil,
            nil
        ))
        return TypewriterLine(
            line: line,
            width: width,
            startUTF16: start,
            lengthUTF16: value.utf16.count
        )
    }

    private static func layout(
        for text: TemplateTextClip
    ) -> TypewriterLayout? {
        let referenceHeight = 1080.0
        let referenceWidth = 1920.0
        let style = text.style
        let fontSize = (style?.fontSize ?? fontSize(for: text.role)) * referenceHeight
        let font = CTFontCreateWithName(
            (style?.fontName ?? "PingFangSC-Semibold") as CFString,
            fontSize,
            nil
        )
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ]
        var lines: [TypewriterLine] = []
        var start = 0
        for rawLine in text.content.split(
            separator: "\n",
            omittingEmptySubsequences: false
        ) {
            let value = String(rawLine)
            if !value.isEmpty {
                lines.append(
                    makeLine(
                        value,
                        start: start,
                        attributes: attributes
                    )
                )
            }
            start += value.utf16.count + 1
        }
        guard !lines.isEmpty else { return nil }
        return TypewriterLayout(
            text: text,
            lines: lines,
            referenceWidth: referenceWidth,
            stagger: 0.055,
            lineSpacing: 0.09,
            capacity: 32
        )
    }
}
