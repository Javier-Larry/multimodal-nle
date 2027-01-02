import EditTools
import Foundation
import TimelineCore

/// Computes which transcript words are actually present on a timeline after
/// edits. Each audio/video clip's word times are mapped through its kept
/// `sourceRange` and `speed` into destination time; words outside the kept
/// source range are dropped, words crossing a trim edge are clipped to the
/// destination range, and everything is rounded onto a configurable grid.
///
/// The service is pure and deterministic: it reads `Project`, `Sequence` and
/// `SemanticAnalysis` only, never the sidecar or media files.
public enum TimelineTranscriptService { // swiftlint:disable:this type_body_length
    private static let tolerance = 1e-6

    /// Resolves `sequenceID`, or the project's root sequence when nil.
    public static func resolveSequence(
        in project: Project,
        sequenceID: SequenceID? = nil
    ) throws(TimelineTranscriptError) -> Sequence {
        if let sequenceID {
            guard let sequence = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw .sequenceNotFound(sequenceID.description)
            }
            return sequence
        }
        guard
            let rootID = project.rootSequenceID,
            let root = project.sequences.first(where: { $0.id == rootID })
        else {
            throw .sequenceNotFound("project has no root sequence")
        }
        return root
    }

    /// Distinct asset ids referenced by speech-bearing clips, in track/clip
    /// order. Text, still-image and nested-sequence clips carry no transcript
    /// of their own, so callers must not fetch sidecar analyses for them.
    public static func referencedAssetIDs(in sequence: Sequence) -> [AssetID] {
        var seen = Set<AssetID>()
        var result: [AssetID] = []
        for track in sequence.tracks {
            for clip in track.clips where clip.sourceKind == .video
                && seen.insert(clip.assetID).inserted {
                result.append(clip.assetID)
            }
        }
        return result
    }

    public static func timelineTranscript(
        project: Project,
        sequenceID: SequenceID? = nil,
        analyses: [SemanticAnalysis],
        options: TimelineTranscriptOptions = .default
    ) throws(TimelineTranscriptError) -> TimelineTranscript {
        let sequence = try resolveSequence(in: project, sequenceID: sequenceID)
        return try timelineTranscript(
            sequence: sequence,
            analyses: analyses,
            options: options
        )
    }

    // swiftlint:disable:next function_body_length
    public static func timelineTranscript(
        sequence: Sequence,
        analyses: [SemanticAnalysis],
        options: TimelineTranscriptOptions = .default
    ) throws(TimelineTranscriptError) -> TimelineTranscript {
        guard options.denominator > 0 else {
            throw .invalidOptions("denominator must be positive")
        }
        let analysesByKey = Dictionary(
            analyses.map { ($0.assetID.lowercased(), $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        var built: [OrderedSegment] = []
        var missing: [String] = []
        for (trackIndex, track) in sequence.tracks.enumerated() {
            for clip in track.clips {
                // Only video clips carry spoken transcripts; text, stills and
                // nested sequences are skipped rather than reported missing.
                guard clip.sourceKind == .video else { continue }
                let key = clip.assetID.description.lowercased()
                guard let analysis = analysesByKey[key] else {
                    if !missing.contains(clip.assetID.description) {
                        missing.append(clip.assetID.description)
                    }
                    continue
                }
                let clipSegments = try clipSegments(
                    clip: clip,
                    trackID: track.id,
                    analysis: analysis,
                    options: options
                )
                for segment in clipSegments {
                    built.append(
                        OrderedSegment(
                            start: segment.words.first?.destinationStart ?? .zero,
                            trackIndex: trackIndex,
                            order: built.count,
                            segment: segment
                        )
                    )
                }
            }
        }
        let ordered = built.sorted(by: OrderedSegment.isOrderedBefore)
        let segments = ordered.map(\.segment)
        let words = segments.flatMap(\.words).sorted { lhs, rhs in
            if lhs.destinationStart != rhs.destinationStart {
                return lhs.destinationStart < rhs.destinationStart
            }
            if lhs.clipID != rhs.clipID {
                return lhs.clipID.description < rhs.clipID.description
            }
            return lhs.id < rhs.id
        }
        return TimelineTranscript(
            sequenceID: sequence.id,
            words: words,
            segments: segments,
            missingAssetIDs: missing
        )
    }

    // MARK: - Per-clip mapping

    private struct OrderedSegment {
        let start: RationalTime
        let trackIndex: Int
        let order: Int
        let segment: TimelineTranscriptSegment

        static func isOrderedBefore(_ lhs: Self, _ rhs: Self) -> Bool {
            if lhs.start != rhs.start {
                return lhs.start < rhs.start
            }
            if lhs.trackIndex != rhs.trackIndex {
                return lhs.trackIndex < rhs.trackIndex
            }
            return lhs.order < rhs.order
        }
    }

    private struct MappingContext {
        let clip: Clip
        let trackID: TrackID
        let assetID: String
        let window: ClipWindow
        let options: TimelineTranscriptOptions
    }

    private struct ClipWindow {
        let keptStart: Double
        let keptEnd: Double
        let destStart: Double
        let destEnd: Double
        let sourceDuration: Double
        let destDuration: Double

        var scale: Double {
            guard sourceDuration > 0 else { return 1 }
            return destDuration / sourceDuration
        }

        func destination(forSource seconds: Double) -> Double {
            destStart + (seconds - keptStart) * scale
        }
    }

    private static func clipWindow(
        clip: Clip,
        assetID: String
    ) throws(TimelineTranscriptError) -> ClipWindow {
        let keptStart = EditTime.seconds(clip.sourceRange.start)
        let keptEnd = EditTime.seconds(clip.sourceRange.end)
        let destStart = EditTime.seconds(clip.destRange.start)
        let destEnd = EditTime.seconds(clip.destRange.end)
        guard keptEnd > keptStart else {
            throw .invalidClip(clipID: clip.id.description, reason: "empty source range")
        }
        guard destEnd > destStart else {
            throw .invalidClip(clipID: clip.id.description, reason: "empty destination range")
        }
        return ClipWindow(
            keptStart: keptStart,
            keptEnd: keptEnd,
            destStart: destStart,
            destEnd: destEnd,
            sourceDuration: keptEnd - keptStart,
            destDuration: destEnd - destStart
        )
    }

    private static func clipSegments(
        clip: Clip,
        trackID: TrackID,
        analysis: SemanticAnalysis,
        options: TimelineTranscriptOptions
    ) throws(TimelineTranscriptError) -> [TimelineTranscriptSegment] {
        let window = try clipWindow(clip: clip, assetID: analysis.assetID)
        var result: [TimelineTranscriptSegment] = []
        for (segmentIndex, segment) in analysis.transcript.enumerated() {
            var mappedWords: [TimelineWord] = []
            for (wordIndex, word) in segment.words.enumerated() {
                if let mapped = mapWord(
                    word,
                    wordIndex: wordIndex,
                    segmentIndex: segmentIndex,
                    context: MappingContext(
                        clip: clip,
                        trackID: trackID,
                        assetID: analysis.assetID,
                        window: window,
                        options: options
                    )
                ) {
                    mappedWords.append(mapped)
                }
            }
            guard !mappedWords.isEmpty else { continue }
            let destRange = unionRange(mappedWords.map(\.destinationRange))
            let sourceRange = unionRange(mappedWords.map(\.sourceRange))
            let clipped = mappedWords.contains(where: \.isClipped)
                || segment.start < window.keptStart - tolerance
                || segment.end > window.keptEnd + tolerance
            result.append(
                TimelineTranscriptSegment(
                    id: "\(clip.id.description)#\(segmentIndex)",
                    assetID: analysis.assetID,
                    trackID: trackID,
                    clipID: clip.id,
                    segmentIndex: segmentIndex,
                    text: TranscriptCaptionPlanner.joinTexts(mappedWords.map(\.text)),
                    words: mappedWords,
                    isClipped: clipped,
                    destinationRange: destRange,
                    sourceRange: sourceRange
                )
            )
        }
        return result
    }

    // swiftlint:disable:next function_body_length
    private static func mapWord(
        _ word: SemanticWord,
        wordIndex: Int,
        segmentIndex: Int,
        context: MappingContext
    ) -> TimelineWord? {
        let clip = context.clip
        let window = context.window
        let options = context.options
        let wordStart = word.start
        let wordEnd = word.end
        guard wordStart.isFinite, wordEnd.isFinite, wordEnd > wordStart else { return nil }
        // Half-open kept range: a word that ends at the trim edge is outside.
        if wordEnd <= window.keptStart + tolerance || wordStart >= window.keptEnd - tolerance {
            return nil
        }
        let clippedStart = max(wordStart, window.keptStart)
        let clippedEnd = min(wordEnd, window.keptEnd)
        guard clippedEnd > clippedStart + tolerance else { return nil }
        let mappedStart = min(max(window.destination(forSource: clippedStart), window.destStart), window.destEnd)
        let mappedEnd = min(max(window.destination(forSource: clippedEnd), window.destStart), window.destEnd)
        guard let destStart = TranscriptTimeGrid.round(
            seconds: mappedStart,
            denominator: options.denominator,
            rounding: options.rounding
        ) else { return nil }
        guard let destEnd = TranscriptTimeGrid.round(
            seconds: mappedEnd,
            denominator: options.denominator,
            rounding: options.rounding
        ) else { return nil }
        let clampedStart = clamp(destStart, to: clip.destRange)
        let clampedEnd = clamp(destEnd, to: clip.destRange)
        guard clampedEnd > clampedStart else { return nil }
        guard
            let srcStart = TranscriptTimeGrid.round(
                seconds: clippedStart,
                denominator: options.denominator,
                rounding: options.rounding
            ),
            let srcEnd = TranscriptTimeGrid.round(
                seconds: clippedEnd,
                denominator: options.denominator,
                rounding: options.rounding
            ),
            srcEnd > srcStart
        else { return nil }
        let edgeClipped = clippedStart > wordStart + tolerance
            || clippedEnd < wordEnd - tolerance
            || clampedStart > destStart
            || clampedEnd < destEnd
        return TimelineWord(
            id: "\(clip.id.description)#\(segmentIndex)#\(wordIndex)",
            assetID: context.assetID,
            trackID: context.trackID,
            clipID: clip.id,
            segmentIndex: segmentIndex,
            wordIndex: wordIndex,
            text: word.text,
            sourceStart: srcStart,
            sourceEnd: srcEnd,
            destinationStart: clampedStart,
            destinationEnd: clampedEnd,
            isClipped: edgeClipped
        )
    }

    private static func clamp(_ time: RationalTime, to range: TimeRange) -> RationalTime {
        if time < range.start { return range.start }
        if time > range.end { return range.end }
        return time
    }

    private static func unionRange(_ ranges: [TimeRange?]) -> TimeRange? {
        let valid = ranges.compactMap { $0 }
        guard let first = valid.first else { return nil }
        var start = first.start
        var end = first.end
        for range in valid.dropFirst() {
            if range.start < start { start = range.start }
            if range.end > end { end = range.end }
        }
        return try? TimeRange(start: start, end: end)
    }
}
