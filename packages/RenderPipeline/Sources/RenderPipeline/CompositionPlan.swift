import CoreMedia
import TimelineCore

/// Errors raised when a timeline cannot be turned into playable media.
public enum RenderPipelineError: Error, Equatable, Sendable {
    case emptyTimeline
    case assetMissing(AssetID)
    case noVideoTrack(AssetID)
    case compositionTrackUnavailable
}

/// One clip placed into composition time.
///
/// `sourceRange` is relative to the asset; `destRange` is relative to the
/// sequence. The plan is pure data so it can be tested without AVFoundation.
public struct CompositionSegment: Hashable, Sendable {
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange

    public init(assetID: AssetID, sourceRange: TimeRange, destRange: TimeRange) {
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destRange = destRange
    }
}

/// Ordered mapping of a video track onto composition time.
public struct CompositionPlan: Hashable, Sendable {
    public let segments: [CompositionSegment]
    public let duration: RationalTime

    public init(segments: [CompositionSegment], duration: RationalTime) {
        self.segments = segments
        self.duration = duration
    }

    /// Clips are already ordered and non-overlapping in L1, so building the
    /// plan is a direct mapping. Gaps stay gaps.
    public static func make(videoTrack: Track) -> CompositionPlan {
        let segments = videoTrack.clips.map { clip in
            CompositionSegment(
                assetID: clip.assetID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange
            )
        }
        return CompositionPlan(
            segments: segments,
            duration: segments.last?.destRange.end ?? .zero
        )
    }
}

/// Converts timeline times to `CMTime` at the L2 boundary.
public enum MediaTime {
    /// Rational seconds map directly to a CMTime timescale. Absurdly large
    /// denominators fall back to microsecond ticks instead of trapping.
    public static func cmTime(_ time: RationalTime) -> CMTime {
        if time.den <= Int64(Int32.max) {
            return CMTime(value: time.num, timescale: Int32(time.den))
        }
        let microseconds = (Double(time.num) / Double(time.den) * 1_000_000).rounded()
        return CMTime(value: Int64(microseconds), timescale: 1_000_000)
    }

    public static func cmTimeRange(_ range: TimeRange) -> CMTimeRange {
        CMTimeRange(start: cmTime(range.start), duration: cmTime(range.duration))
    }
}
