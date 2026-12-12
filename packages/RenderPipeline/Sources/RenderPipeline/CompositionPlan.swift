import CoreMedia
import TimelineCore

/// Errors raised when a timeline cannot be turned into playable media.
public enum RenderPipelineError: Error, Equatable, Sendable {
    case emptyTimeline
    case assetMissing(AssetID)
    case noVideoTrack(AssetID)
    case compositionTrackUnavailable
    case invalidRenderSettings
    case lutInvalid(path: String, reason: String)
    case imageInvalid(AssetID)
}

/// One clip placed into composition time.
///
/// `sourceRange` is relative to the asset; `destRange` is relative to the
/// sequence. The plan is pure data so it can be tested without AVFoundation.
public struct CompositionSegment: Hashable, Sendable {
    public let assetID: AssetID
    public let sourceKind: ClipSourceKind
    public let text: ClipText?
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let transform: ClipTransform
    public let blendMode: ClipBlendMode
    public let transitionOut: Transition?
    public let speed: ClipSpeed
    public let animation: ClipAnimation?
    public let audio: ClipAudioSettings
    public let color: ClipColorGrade
    public let lut: ClipLUT?
    public let chromaKey: ClipChromaKey?
    public let masks: [ClipMask]

    public init(
        assetID: AssetID,
        sourceKind: ClipSourceKind = .video,
        text: ClipText? = nil,
        sourceRange: TimeRange,
        destRange: TimeRange,
        transform: ClipTransform = .identity,
        blendMode: ClipBlendMode = .normal,
        transitionOut: Transition? = nil,
        speed: ClipSpeed = .normal,
        animation: ClipAnimation? = nil,
        audio: ClipAudioSettings = .unity,
        color: ClipColorGrade = .identity,
        lut: ClipLUT? = nil,
        chromaKey: ClipChromaKey? = nil,
        masks: [ClipMask] = []
    ) {
        self.assetID = assetID
        self.sourceKind = sourceKind
        self.text = text
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.transform = transform
        self.blendMode = blendMode
        self.transitionOut = transitionOut
        self.speed = speed
        self.animation = animation
        self.audio = audio
        self.color = color
        self.lut = lut
        self.chromaKey = chromaKey
        self.masks = masks
    }
}

/// Ordered mapping of a sequence onto composition time.
///
/// Video is flattened to one topmost-wins segment list so the AVFoundation
/// path stays a single video track until the Metal compositor arrives. Audio
/// keeps one segment list per audible track; AVFoundation mixes those tracks.
public struct CompositionPlan: Hashable, Sendable {
    /// One segment list per visible video track, in display order (top first).
    /// The Metal compositor draws these as layers; `videoSegments` remains the
    /// older topmost-wins flattening for compatibility.
    public let videoTracks: [[CompositionSegment]]
    public let videoSegments: [CompositionSegment]
    public let audioTracks: [[CompositionSegment]]
    /// Audio carried by video clips, one segment list per video track.
    ///
    /// Kept separate from `audioTracks` so callers can tell music/voice-over
    /// tracks apart from the sound that came with the picture. A video track's
    /// mute flag controls this audio; hiding the track only hides its picture.
    public let embeddedAudioTracks: [[CompositionSegment]]
    public let duration: RationalTime

    /// Single-track compatibility accessor.
    public var segments: [CompositionSegment] { videoSegments }

    /// Every audio list that must be mixed, in a stable order.
    public var allAudioTracks: [[CompositionSegment]] {
        audioTracks + embeddedAudioTracks
    }

    public init(
        videoSegments: [CompositionSegment],
        videoTracks: [[CompositionSegment]] = [],
        audioTracks: [[CompositionSegment]] = [],
        embeddedAudioTracks: [[CompositionSegment]] = [],
        duration: RationalTime
    ) {
        self.videoSegments = videoSegments
        self.videoTracks = videoTracks.isEmpty && !videoSegments.isEmpty
            ? [videoSegments]
            : videoTracks
        self.audioTracks = audioTracks
        self.embeddedAudioTracks = embeddedAudioTracks
        self.duration = duration
    }

    public init(segments: [CompositionSegment], duration: RationalTime) {
        self.init(videoSegments: segments, duration: duration)
    }

    /// Clips are already ordered and non-overlapping in L1, so building the
    /// plan is a direct mapping. Gaps stay gaps.
    public static func make(videoTrack: Track) -> CompositionPlan {
        let segments = videoTrack.clips.map(segment)
        return CompositionPlan(
            videoSegments: segments,
            videoTracks: [segments],
            duration: segments.last?.destRange.end ?? .zero
        )
    }

    /// Builds a multi-track plan from a sequence.
    ///
    /// Video uses topmost-wins semantics: the first visible video track that
    /// covers an interval contributes it. Hidden tracks are skipped. Muted
    /// audio tracks are skipped; every other audio track becomes its own
    /// segment list so AVFoundation can mix them.
    public static func make(sequence: Sequence) throws -> CompositionPlan {
        let visibleVideoTracks = sequence.tracks
            .filter { $0.kind == .video && !$0.isHidden }
        let videoLayers = visibleVideoTracks.map(\.clips)
        let videoTracks = videoLayers.map { $0.map(segment) }
        let videoSegments = try flattenVideo(layers: videoLayers)
        let audioTracks = sequence.tracks
            .filter { $0.kind == .audio && !$0.isMuted }
            .map { $0.clips.map(segment) }

        // Video clips keep the sound they were shot with. Hiding a video track
        // only hides the picture; muting it is the explicit way to drop its
        // embedded audio. This mirrors how editors separate "hide" and "mute".
        let embeddedAudioTracks = sequence.tracks
            .filter { $0.kind == .video && !$0.isMuted }
            .map { track in
                track.clips
                    .filter { $0.sourceKind == .video && $0.audioMode == .embedded }
                    .map(segment)
            }
            .filter { !$0.isEmpty }

        let duration = sequence.tracks
            .flatMap(\.clips)
            .map(\.destRange.end)
            .max() ?? .zero

        return CompositionPlan(
            videoSegments: videoSegments,
            videoTracks: videoTracks,
            audioTracks: audioTracks,
            embeddedAudioTracks: embeddedAudioTracks,
            duration: duration
        )
    }

    private static func flattenVideo(layers: [[Clip]]) throws -> [CompositionSegment] {
        let boundaries = layers
            .flatMap { $0 }
            .flatMap { [$0.destRange.start, $0.destRange.end] }
            .sorted()
        let uniqueBoundaries = boundaries.reduce(into: [RationalTime]()) { result, time in
            if result.last != time {
                result.append(time)
            }
        }
        guard uniqueBoundaries.count > 1 else { return [] }

        var segments: [CompositionSegment] = []
        for index in 0..<(uniqueBoundaries.count - 1) {
            let start = uniqueBoundaries[index]
            let end = uniqueBoundaries[index + 1]
            guard start < end else { continue }

            for clips in layers {
                guard
                    let clip = clips.first(where: {
                        $0.destRange.start <= start && end <= $0.destRange.end
                    })
                else { continue }

                let offset = try start - clip.destRange.start
                let sourceOffset = try clip.speed.sourceDuration(forDestination: offset)
                let sourceLength = try clip.speed.sourceDuration(
                    forDestination: end - start
                )
                let sourceStart = try clip.sourceRange.start + sourceOffset
                let sourceEnd = try sourceStart + sourceLength
                try append(
                    CompositionSegment(
                        assetID: clip.assetID,
                        sourceKind: clip.sourceKind,
                        text: clip.text,
                        sourceRange: TimeRange(start: sourceStart, end: sourceEnd),
                        destRange: TimeRange(start: start, end: end),
                        transform: clip.transform,
                        blendMode: clip.blendMode,
                        speed: clip.speed,
                        color: clip.color,
                        lut: clip.lut,
                        chromaKey: clip.chromaKey,
                        masks: clip.masks
                    ),
                    to: &segments
                )
                break
            }
        }
        return segments
    }

    /// Adjacent intervals from the same asset merge back into one segment so
    /// split points from lower layers do not fragment the output.
    private static func append(
        _ segment: CompositionSegment,
        to segments: inout [CompositionSegment]
    ) throws {
        guard let last = segments.last else {
            segments.append(segment)
            return
        }
        let isContiguous = last.assetID == segment.assetID
            && last.sourceKind == segment.sourceKind
            && last.text == segment.text
            && last.destRange.end == segment.destRange.start
            && last.sourceRange.end == segment.sourceRange.start
            && last.transform == segment.transform
            && last.blendMode == segment.blendMode
            && last.speed == segment.speed
            && last.animation == segment.animation
            && last.audio == segment.audio
            && last.color == segment.color
            && last.lut == segment.lut
            && last.chromaKey == segment.chromaKey
            && last.masks == segment.masks
        guard isContiguous else {
            segments.append(segment)
            return
        }
        segments[segments.count - 1] = try CompositionSegment(
            assetID: last.assetID,
            sourceKind: last.sourceKind,
            text: last.text,
            sourceRange: TimeRange(
                start: last.sourceRange.start,
                end: segment.sourceRange.end
            ),
            destRange: TimeRange(start: last.destRange.start, end: segment.destRange.end),
            transform: last.transform,
            blendMode: last.blendMode,
            speed: last.speed,
            animation: last.animation,
            audio: last.audio,
            color: last.color,
            lut: last.lut,
            chromaKey: last.chromaKey,
            masks: last.masks
        )
    }

    private static func segment(_ clip: Clip) -> CompositionSegment {
        CompositionSegment(
            assetID: clip.assetID,
            sourceKind: clip.sourceKind,
            text: clip.text,
            sourceRange: clip.sourceRange,
            destRange: clip.destRange,
            transform: clip.transform,
            blendMode: clip.blendMode,
            transitionOut: clip.transitionOut,
            speed: clip.speed,
            animation: clip.animation,
            audio: clip.audio,
            color: clip.color,
            lut: clip.lut,
            chromaKey: clip.chromaKey,
            masks: clip.masks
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

    public static func rationalTime(_ time: CMTime) -> RationalTime? {
        guard time.isValid, time.timescale > 0 else {
            return nil
        }
        return try? RationalTime(
            num: time.value,
            den: Int64(time.timescale)
        )
    }
}
