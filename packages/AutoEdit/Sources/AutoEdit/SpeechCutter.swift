import EditTools
import Foundation

/// One keep-segment derived from whisper word timestamps.
public struct SpeechSegment: Codable, Hashable, Sendable {
    public let start: Double
    public let end: Double
    public let text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

/// Turns whisper segments into sentence-sized keep cuts.
public enum SpeechCutter {
    public static func cuts(
        from segments: [SemanticTranscriptSegment],
        minimumSeconds: Double = 0.3
    ) -> [SpeechSegment] {
        var raw: [SpeechSegment] = []
        for segment in segments {
            raw.append(contentsOf: phraseCuts(for: segment))
        }
        var cuts: [SpeechSegment] = []
        var cursor = 0.0
        for cut in raw {
            guard !isFiller(cut.text) else { continue }
            var start = max(0, cut.start)
            if cursor > 0 {
                start = max(start, cursor + 0.02)
            }
            guard cut.end - start >= minimumSeconds else { continue }
            cuts.append(
                SpeechSegment(start: start, end: cut.end, text: cut.text)
            )
            cursor = cut.end
        }
        return cuts
    }

    public static func trimmed(
        _ cuts: [SpeechSegment],
        targetSeconds: Double?,
        minimumSeconds: Double = 0.3
    ) -> [SpeechSegment] {
        guard let targetSeconds, targetSeconds > 0 else { return cuts }
        var kept: [SpeechSegment] = []
        var total = 0.0
        for cut in cuts {
            let available = targetSeconds - total
            guard available >= minimumSeconds else { break }
            let duration = cut.end - cut.start
            if duration <= available {
                kept.append(cut)
                total += duration
                continue
            }
            kept.append(
                SpeechSegment(
                    start: cut.start,
                    end: cut.start + available,
                    text: cut.text
                )
            )
            break
        }
        return kept
    }

    private static func phraseCuts(
        for segment: SemanticTranscriptSegment
    ) -> [SpeechSegment] {
        let words = segment.words
        guard !words.isEmpty else {
            return [
                SpeechSegment(
                    start: segment.start,
                    end: segment.end,
                    text: simplified(segment.text)
                )
            ]
        }
        var cuts: [SpeechSegment] = []
        var current: [SemanticWord] = []
        var previousEnd = words[0].start
        for word in words {
            if !current.isEmpty, word.start - previousEnd > 0.35 {
                cuts.append(cut(from: current))
                current = []
            }
            current.append(word)
            if endsSentence(word.text) {
                cuts.append(cut(from: current))
                current = []
            }
            previousEnd = word.end
        }
        if !current.isEmpty {
            cuts.append(cut(from: current))
        }
        return cuts
    }

    private static func cut(from words: [SemanticWord]) -> SpeechSegment {
        let start = (words.first?.start ?? 0) - 0.05
        let end = (words.last?.end ?? 0) + 0.08
        let text = simplified(words.map(\.text).joined())
        return SpeechSegment(start: max(0, start), end: end, text: text)
    }

    /// Whisper-small often emits Traditional Chinese for Mandarin audio.
    static func simplified(_ text: String) -> String {
        let transform = StringTransform("Traditional-Simplified")
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    private static func endsSentence(_ text: String) -> Bool {
        text.contains { "。！？!?；;".contains($0) }
    }

    private static func isFiller(_ text: String) -> Bool {
        let meaningful = text.filter { character in
            !character.isWhitespace
                && !character.isPunctuation
                && !character.isSymbol
        }
        let fillerOnly = Set("嗯啊呃额哦呀吧呢嘛")
        let remainder = meaningful.filter { !fillerOnly.contains($0) }
        return remainder.isEmpty
    }
}
