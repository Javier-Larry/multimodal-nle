import EditTools
import Foundation
import TimelineCore

/// Turns speech cuts into subtitle text clips on destination time.
///
/// Subtitles are plain timeline text clips rather than a separate render
/// feature: the existing Metal compositor draws them, so "burn-in" export is
/// the same path as any other text overlay.
public enum SubtitleBuilder {
    public static let defaultMaxCharacters = 16

    public static func clips(
        cuts: [SpeechSegment],
        destinations: [TimeRange],
        maxCharacters: Int = defaultMaxCharacters,
        positionY: Double = -0.36,
        style: SubtitleStyle? = nil
    ) -> [TemplateTextClip] {
        guard maxCharacters > 2 else { return [] }
        var result: [TemplateTextClip] = []
        for (cut, destination) in zip(cuts, destinations) {
            result.append(contentsOf: split(
                text: cut.text,
                destination: destination,
                maxCharacters: maxCharacters,
                positionY: positionY,
                style: style
            ))
        }
        return result
    }

    /// Splits one spoken sentence across its destination window. Longer lines
    /// are broken near punctuation so a subtitle never overflows the frame.
    /// When a style is supplied it supersedes `positionY` and the legacy look.
    public static func split(
        text: String,
        destination: TimeRange,
        maxCharacters: Int = defaultMaxCharacters,
        positionY: Double = -0.36,
        style: SubtitleStyle? = nil
    ) -> [TemplateTextClip] {
        let pieces = chunks(text, maxCharacters: maxCharacters)
        guard !pieces.isEmpty else { return [] }
        let total = EditTime.seconds(destination.duration)
        guard total > 0.05 else { return [] }
        let destinationEnd = EditTime.seconds(destination.end)
        let weights = pieces.map { max(1, $0.count) }
        let weightSum = Double(weights.reduce(0, +))
        var cursor = EditTime.seconds(destination.start)
        var result: [TemplateTextClip] = []
        for (index, piece) in pieces.enumerated() {
            let span = total * Double(weights[index]) / weightSum
            let end = index == pieces.count - 1
                ? destinationEnd
                : min(cursor + span, destinationEnd)
            defer { cursor = end }
            guard end - cursor > 0.08,
                  let startTime = EditTime.time(
                      seconds: cursor,
                      denominator: 1000
                  ),
                  let endTime = EditTime.time(
                      seconds: end,
                      denominator: 1000
                  ),
                  startTime < endTime,
                  let range = try? TimeRange(start: startTime, end: endTime)
            else {
                continue
            }
            result.append(
                TemplateTextClip(
                    content: piece,
                    destRange: range,
                    role: .subtitle,
                    positionY: style?.positionY ?? positionY,
                    entrance: .fade,
                    style: style
                )
            )
        }
        return result
    }

    static func chunks(
        _ text: String,
        maxCharacters: Int
    ) -> [String] {
        let cleaned = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard cleaned.count > maxCharacters else {
            return cleaned.isEmpty ? [] : [cleaned]
        }
        var result: [String] = []
        var current = ""
        for character in cleaned {
            current.append(character)
            let longEnoughToBreak = current.count >= maxCharacters / 2
            if longEnoughToBreak, isBreak(character) {
                append(current, to: &result)
                current = ""
            } else if current.count >= maxCharacters {
                append(current, to: &result)
                current = ""
            }
        }
        append(current, to: &result)
        return result
    }

    private static func append(_ value: String, to result: inout [String]) {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        result.append(trimmed)
    }

    private static func isBreak(_ character: Character) -> Bool {
        character.isWhitespace || "，。！？、；：,.!?;:".contains(character)
    }
}
