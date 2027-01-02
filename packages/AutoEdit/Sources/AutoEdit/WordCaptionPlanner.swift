import Foundation
import TimelineCore

/// Turns transcript words into sorted, non-overlapping caption pieces. Planning
/// is pure and deterministic: invalid words are skipped, degenerate timings are
/// repaired onto a shared rational grid, and overlapping groups are pushed
/// forward instead of being dropped.
public enum WordCaptionPlanner {
    /// Plans pieces from the destination timings of a timeline transcript.
    public static func pieces(
        for transcript: TimelineTranscript,
        template: WordCaptionTemplate = .pop,
        options: WordCaptionOptions = .default
    ) -> [WordCaptionPiece] {
        let timings = transcript.words.map(WordTiming.init)
        return pieces(for: timings, template: template, options: options)
    }

    /// Plans pieces from explicit word timings in seconds.
    public static func pieces(
        for words: [WordTiming],
        template: WordCaptionTemplate = .pop,
        options: WordCaptionOptions = .default
    ) -> [WordCaptionPiece] {
        let resolved = options.resolved
        let ordered = normalizedWords(words, options: resolved).sorted { lhs, rhs in
            if lhs.start != rhs.start {
                return lhs.start < rhs.start
            }
            if lhs.end != rhs.end {
                return lhs.end < rhs.end
            }
            return lhs.sourceIndex < rhs.sourceIndex
        }
        guard !ordered.isEmpty else {
            return []
        }
        let minimumDuration = resolved.minimumDuration
        var pieces: [WordCaptionPiece] = []
        var cursor = RationalTime.zero
        var index = 0
        while index < ordered.count {
            let groupEnd = min(index + resolved.maxWordsPerLine, ordered.count)
            let group = Array(ordered[index..<groupEnd])
            if let piece = makePiece(
                from: group,
                cursor: &cursor,
                template: template,
                minimumDuration: minimumDuration
            ) {
                pieces.append(piece)
            }
            index = groupEnd
        }
        return pieces
    }

    // MARK: - Normalization

    private struct Word {
        let sourceIndex: Int
        let text: String
        let start: RationalTime
        let end: RationalTime
    }

    private static func normalizedWords(
        _ words: [WordTiming],
        options: WordCaptionOptions
    ) -> [Word] {
        var normalized: [Word] = []
        normalized.reserveCapacity(words.count)
        for (sourceIndex, word) in words.enumerated() {
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, word.startSeconds.isFinite, word.endSeconds.isFinite else {
                continue
            }
            let rawStart = max(word.startSeconds, 0)
            let rawEnd = max(word.endSeconds, rawStart + options.minimumDurationSeconds)
            guard
                let start = TranscriptTimeGrid.round(
                    seconds: rawStart,
                    denominator: options.denominator,
                    rounding: .nearest
                ),
                let roundedEnd = TranscriptTimeGrid.round(
                    seconds: rawEnd,
                    denominator: options.denominator,
                    rounding: .nearest
                )
            else {
                continue
            }
            var end = roundedEnd
            if end <= start {
                // Two close timestamps can collapse onto one tick; keep the
                // piece renderable by extending it by one tick.
                guard
                    let tick = try? RationalTime(num: 1, den: options.denominator),
                    let extended = try? start + tick,
                    extended > start
                else {
                    continue
                }
                end = extended
            }
            normalized.append(Word(sourceIndex: sourceIndex, text: text, start: start, end: end))
        }
        return normalized
    }

    private static func makePiece(
        from group: [Word],
        cursor: inout RationalTime,
        template: WordCaptionTemplate,
        minimumDuration: RationalTime
    ) -> WordCaptionPiece? {
        guard let first = group.first, let last = group.last else {
            return nil
        }
        let start = max(first.start, cursor)
        var end = max(last.end, start)
        if let minimumEnd = try? start + minimumDuration, end < minimumEnd {
            end = minimumEnd
        }
        guard end > start else {
            return nil
        }
        let text = TranscriptCaptionPlanner.joinTexts(group.map(\.text))
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        guard let destRange = try? TimeRange(start: start, end: end) else {
            return nil
        }
        cursor = end
        return WordCaptionPiece(
            text: text,
            destRange: destRange,
            wordIndex: first.sourceIndex,
            template: template
        )
    }
}
