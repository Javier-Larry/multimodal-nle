import Foundation
import TimelineCore

/// Rounding policy when mapping transcript times onto a common timeline grid.
public enum TranscriptRounding: String, Codable, Hashable, Sendable {
    case nearest
    case floor
    case ceil
}

/// Controls how source-relative word times become destination `RationalTime`.
public struct TimelineTranscriptOptions: Hashable, Sendable {
    /// Destination grid denominator (default 1 ms). Source seconds are rounded
    /// to this denominator when mapped, independent of the sequence frame rate.
    public var denominator: Int64
    public var rounding: TranscriptRounding

    public init(denominator: Int64 = 1_000, rounding: TranscriptRounding = .nearest) {
        self.denominator = denominator
        self.rounding = rounding
    }

    public static let `default` = TimelineTranscriptOptions()
}

/// A typed failure while computing the timeline transcript.
public enum TimelineTranscriptError: Error, Equatable, Sendable {
    /// No sequence matched the requested id or the project has no root.
    case sequenceNotFound(String)
    /// A clip's source range cannot be mapped through the transcript.
    case invalidClip(clipID: String, reason: String)
    /// A word overlaps a gap left by a trimmed clip.
    case clippedWordOverlap(
        assetID: String,
        clipID: String,
        wordStart: Double,
        wordEnd: Double,
        keptStart: Double,
        keptEnd: Double
    )
    /// Options are invalid (non-positive denominator).
    case invalidOptions(String)

    public var message: String {
        switch self {
        case let .sequenceNotFound(id):
            "Sequence not found: \(id)."
        case let .invalidClip(clipID, reason):
            "Invalid clip \(clipID): \(reason)."
        case let .clippedWordOverlap(assetID, clipID, wordStart, wordEnd, keptStart, keptEnd):
            "Word [\(wordStart), \(wordEnd)) from asset \(assetID) clip \(clipID) "
                + "straddles the kept source range [\(keptStart), \(keptEnd)); trim the asset transcript."
        case let .invalidOptions(reason):
            "Invalid transcript options: \(reason)."
        }
    }
}

/// One transcript word that survives the edit and sits at a destination time.
public struct TimelineWord: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let assetID: String
    public let trackID: TrackID
    public let clipID: ClipID
    public let segmentIndex: Int
    public let wordIndex: Int
    public let text: String
    /// Source media time of the word in the analyzed asset.
    public let sourceStart: RationalTime
    public let sourceEnd: RationalTime
    /// Destination timeline time after trim/speed mapping and clipping.
    public let destinationStart: RationalTime
    public let destinationEnd: RationalTime
    /// True when the clip's kept source range cut at least one edge of the word.
    public let isClipped: Bool

    public init(
        id: String,
        assetID: String,
        trackID: TrackID,
        clipID: ClipID,
        segmentIndex: Int,
        wordIndex: Int,
        text: String,
        sourceStart: RationalTime,
        sourceEnd: RationalTime,
        destinationStart: RationalTime,
        destinationEnd: RationalTime,
        isClipped: Bool
    ) {
        self.id = id
        self.assetID = assetID
        self.trackID = trackID
        self.clipID = clipID
        self.segmentIndex = segmentIndex
        self.wordIndex = wordIndex
        self.text = text
        self.sourceStart = sourceStart
        self.sourceEnd = sourceEnd
        self.destinationStart = destinationStart
        self.destinationEnd = destinationEnd
        self.isClipped = isClipped
    }

    public var destinationRange: TimeRange? {
        try? TimeRange(start: destinationStart, end: destinationEnd)
    }

    public var sourceRange: TimeRange? {
        try? TimeRange(start: sourceStart, end: sourceEnd)
    }

    public var durationSeconds: Double {
        Double(destinationEnd.num * destinationStart.den - destinationStart.num * destinationEnd.den)
            / Double(destinationStart.den * destinationEnd.den)
    }
}

/// Transcript words grouped under the source segment they came from, in
/// destination order.
public struct TimelineTranscriptSegment: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let assetID: String
    public let trackID: TrackID
    public let clipID: ClipID
    public let segmentIndex: Int
    public let text: String
    public let words: [TimelineWord]
    public let isClipped: Bool
    public let destinationRange: TimeRange?
    public let sourceRange: TimeRange?

    public init(
        id: String,
        assetID: String,
        trackID: TrackID,
        clipID: ClipID,
        segmentIndex: Int,
        text: String,
        words: [TimelineWord],
        isClipped: Bool,
        destinationRange: TimeRange?,
        sourceRange: TimeRange?
    ) {
        self.id = id
        self.assetID = assetID
        self.trackID = trackID
        self.clipID = clipID
        self.segmentIndex = segmentIndex
        self.text = text
        self.words = words
        self.isClipped = isClipped
        self.destinationRange = destinationRange
        self.sourceRange = sourceRange
    }
}

/// The words actually present on a timeline after edits, sorted by destination
/// time, with gap/clip metadata preserved.
public struct TimelineTranscript: Codable, Hashable, Sendable {
    public let sequenceID: SequenceID
    public let words: [TimelineWord]
    public let segments: [TimelineTranscriptSegment]
    /// Assets referenced by the sequence with no analysis supplied.
    public let missingAssetIDs: [String]

    public init(
        sequenceID: SequenceID,
        words: [TimelineWord],
        segments: [TimelineTranscriptSegment],
        missingAssetIDs: [String] = []
    ) {
        self.sequenceID = sequenceID
        self.words = words
        self.segments = segments
        self.missingAssetIDs = missingAssetIDs
    }

    public var isEmpty: Bool { words.isEmpty }

    public var plainText: String {
        TranscriptCaptionPlanner.joinTexts(words.map(\.text))
    }

    /// Words overlapping a destination range; words are clipped to the range so
    /// callers can select exactly the words spoken in a visible window.
    public func words(in range: TimeRange) -> [TimelineWord] {
        words.filter { word in
            word.destinationStart < range.end && word.destinationEnd > range.start
        }
    }

    /// Segments with destination overlap in `range`.
    public func segments(in range: TimeRange) -> [TimelineTranscriptSegment] {
        segments.filter { segment in
            guard let segmentRange = segment.destinationRange else { return false }
            return segmentRange.start < range.end && segmentRange.end > range.start
        }
    }

    public func words(forAsset assetID: String) -> [TimelineWord] {
        let key = assetID.lowercased()
        return words.filter { $0.assetID.lowercased() == key }
    }
}

/// Pure rounding helper shared by transcript and caption code so both place
/// times on the same destination grid.
public enum TranscriptTimeGrid {
    public static func round(
        _ time: RationalTime,
        denominator: Int64,
        rounding: TranscriptRounding
    ) -> RationalTime {
        guard denominator > 0 else { return time }
        let seconds = Double(time.num) / Double(time.den)
        let scaled = seconds * Double(denominator)
        guard scaled.isFinite, abs(scaled) < 9e15 else { return time }
        let units: Double
        switch rounding {
        case .nearest:
            units = scaled.rounded()
        case .floor:
            units = scaled.rounded(.down)
        case .ceil:
            units = scaled.rounded(.up)
        }
        return (try? RationalTime(num: Int64(units), den: denominator)) ?? time
    }

    public static func round(
        seconds: Double,
        denominator: Int64,
        rounding: TranscriptRounding
    ) -> RationalTime? {
        guard seconds.isFinite, denominator > 0 else { return nil }
        let scaled = seconds * Double(denominator)
        guard scaled.isFinite, abs(scaled) < 9e15 else { return nil }
        let units: Double
        switch rounding {
        case .nearest:
            units = scaled.rounded()
        case .floor:
            units = scaled.rounded(.down)
        case .ceil:
            units = scaled.rounded(.up)
        }
        return try? RationalTime(num: Int64(units), den: denominator)
    }
}
