// swiftlint:disable file_length type_body_length function_body_length cyclomatic_complexity identifier_name
import Foundation
import TimelineCore

public enum TextTrackingError: Error, Equatable, Sendable {
    case noValidSamples
    case invalidTiming
    case invalidOptions
}

/// Where a tracked source window lands on the text clip's local timeline.
///
/// Source time `t` maps to local destination time
/// `destinationOffset + (t - sourceStart) / speed`. `speed` is source seconds
/// per destination second, matching `ClipSpeed`.
public struct TextTrackingTiming: Hashable, Sendable {
    public let sourceStart: RationalTime
    public let destinationOffset: RationalTime
    public let clipDuration: RationalTime
    public let speed: Double

    public init(
        sourceStart: RationalTime = .zero,
        destinationOffset: RationalTime = .zero,
        clipDuration: RationalTime,
        speed: Double = 1
    ) {
        self.sourceStart = sourceStart
        self.destinationOffset = destinationOffset
        self.clipDuration = clipDuration
        self.speed = speed
    }
}

public struct TextTrackingOptions: Hashable, Sendable {
    /// Neighbors on each side averaged before keyframes are written. A higher
    /// value steadies hand-held tracking at the cost of lag on fast moves.
    public var smoothingRadius: Int
    /// Maximum vertical error (in frame heights) removed by simplification.
    /// Zero keeps every quantized sample.
    public var simplifyTolerance: Double
    /// 0 keeps the text scale fixed; 1 follows the tracked box height fully.
    public var followScale: Double
    /// Box-height ratios are clamped to `1 / maxScaleRatio ... maxScaleRatio`.
    public var maxScaleRatio: Double
    /// Rational time denominator used for keyframe timestamps.
    public var keyframeDenominator: Int64

    public init(
        smoothingRadius: Int = 2,
        simplifyTolerance: Double = 0.0005,
        followScale: Double = 0,
        maxScaleRatio: Double = 1.5,
        keyframeDenominator: Int64 = 600
    ) {
        self.smoothingRadius = smoothingRadius
        self.simplifyTolerance = simplifyTolerance
        self.followScale = followScale
        self.maxScaleRatio = maxScaleRatio
        self.keyframeDenominator = keyframeDenominator
    }
}

public struct TextTrackingResult: Sendable, Equatable {
    public let animation: ClipAnimation
    public let keyframeCount: Int
    public let trackedSamples: Int
    public let lostSamples: Int
}

/// Converts a tracked path into ordinary transform keyframes.
///
/// Tracking results are intentionally indistinguishable from hand-authored
/// animation in the model, so export, undo, trimming, and speed remapping need
/// no tracking-specific branches. Offsets are relative to the first valid
/// sample, which keeps the author's initial text placement intact.
public enum TextTracker {
    public static func animation(
        samples: [TrackingSample],
        timing: TextTrackingTiming,
        baseTransform: ClipTransform = .identity,
        existing: ClipAnimation? = nil,
        options: TextTrackingOptions = TextTrackingOptions()
    ) throws -> TextTrackingResult {
        try validate(timing: timing, options: options)
        let anchor = samples.first(where: { !$0.isLost })
        guard let anchor else {
            throw TextTrackingError.noValidSamples
        }

        let clipDurationSeconds = timing.clipDuration.renderSeconds
        let sourceStart = timing.sourceStart.renderSeconds
        let destinationOffset = timing.destinationOffset.renderSeconds
        let sorted = samples.sorted { $0.time < $1.time }

        struct RawPoint {
            let time: Double
            var x: Double
            var y: Double
            var height: Double
            var isLost: Bool
        }
        var raw: [RawPoint] = []
        var lastKnown: TrackingSample?
        for sample in sorted {
            let destination = destinationOffset + (sample.time - sourceStart) / timing.speed
            guard destination >= -1e-9, destination <= clipDurationSeconds + 1e-9 else {
                continue
            }
            if sample.isLost {
                guard let lastKnown else { continue }
                raw.append(
                    RawPoint(
                        time: destination,
                        x: lastKnown.centerX,
                        y: lastKnown.centerY,
                        height: lastKnown.height,
                        isLost: true
                    )
                )
            } else {
                lastKnown = sample
                raw.append(
                    RawPoint(
                        time: destination,
                        x: sample.centerX,
                        y: sample.centerY,
                        height: sample.height,
                        isLost: false
                    )
                )
            }
        }
        guard !raw.isEmpty else {
            throw TextTrackingError.noValidSamples
        }
        raw.sort { $0.time < $1.time }

        // Centered moving average over all samples, then re-hold lost points so
        // smoothing cannot drift text across an occlusion gap.
        let radius = options.smoothingRadius
        var smoothed = raw
        if radius > 0, raw.count > 2 {
            for index in raw.indices {
                let lower = max(raw.startIndex, index - radius)
                let upper = min(raw.endIndex - 1, index + radius)
                var sumX = 0.0
                var sumY = 0.0
                for neighbor in lower...upper {
                    sumX += raw[neighbor].x
                    sumY += raw[neighbor].y
                }
                let count = Double(upper - lower + 1)
                smoothed[index].x = sumX / count
                smoothed[index].y = sumY / count
            }
        }
        for index in smoothed.indices where smoothed[index].isLost {
            let previous = smoothed[..<index].last(where: { !$0.isLost }) ?? smoothed[index]
            smoothed[index].x = previous.x
            smoothed[index].y = previous.y
        }
        // A gap between valid samples holds the last value until the next
        // valid sample; the following valid value then animates forward.
        var heldX = smoothed.first?.x ?? anchor.centerX
        var heldY = smoothed.first?.y ?? anchor.centerY
        for index in smoothed.indices {
            if smoothed[index].isLost {
                smoothed[index].x = heldX
                smoothed[index].y = heldY
            } else {
                heldX = smoothed[index].x
                heldY = smoothed[index].y
            }
        }

        // Deltas are measured from the first smoothed valid sample so the
        // first keyframe lands exactly on the authored transform.
        let origin = smoothed.first(where: { !$0.isLost }) ?? smoothed[0]
        struct Keyframe {
            let time: RationalTime
            var x: Double
            var y: Double
            var scale: Double
        }
        var keyframes: [Keyframe] = []
        for point in smoothed {
            let quantized = try quantize(
                point.time,
                duration: timing.clipDuration,
                denominator: options.keyframeDenominator
            )
            let deltaX = point.x - origin.x
            let deltaY = point.y - origin.y
            let ratio: Double
            if options.followScale > 0, anchor.height > 0 {
                let rawRatio = point.height / anchor.height
                let clamped = min(
                    max(rawRatio, 1 / options.maxScaleRatio),
                    options.maxScaleRatio
                )
                ratio = 1 + (clamped - 1) * options.followScale
            } else {
                ratio = 1
            }
            let frame = Keyframe(
                time: quantized,
                x: baseTransform.positionX + deltaX,
                y: baseTransform.positionY + deltaY,
                scale: baseTransform.scale * ratio
            )
            guard frame.x.isFinite, frame.y.isFinite,
                  frame.scale.isFinite, frame.scale > 0
            else {
                continue
            }
            if let last = keyframes.last {
                if frame.time == last.time {
                    keyframes[keyframes.count - 1] = frame
                    continue
                }
                guard frame.time > last.time else { continue }
            }
            keyframes.append(frame)
        }
        guard !keyframes.isEmpty else {
            throw TextTrackingError.noValidSamples
        }

        let xPoints = keyframes.map { (time: $0.time.renderSeconds, value: $0.x) }
        let yPoints = keyframes.map { (time: $0.time.renderSeconds, value: $0.y) }
        let scalePoints = keyframes.map { (time: $0.time.renderSeconds, value: $0.scale) }
        let xKept = keptIndices(xPoints, tolerance: options.simplifyTolerance)
        let yKept = keptIndices(yPoints, tolerance: options.simplifyTolerance)
        let scaleKept = keptIndices(scalePoints, tolerance: options.simplifyTolerance)

        let xTrack = try TransformTrack(
            property: .positionX,
            keyframes: xKept.map { index in
                try TransformKeyframe(
                    time: keyframes[index].time,
                    value: keyframes[index].x
                )
            }
        )
        let yTrack = try TransformTrack(
            property: .positionY,
            keyframes: yKept.map { index in
                try TransformKeyframe(
                    time: keyframes[index].time,
                    value: keyframes[index].y
                )
            }
        )
        var tracks = existing?.tracks.filter { track in
            !replacedProperties(options: options).contains(track.property)
        } ?? []
        tracks.append(xTrack)
        tracks.append(yTrack)
        if options.followScale > 0 {
            let scaleTrack = try TransformTrack(
                property: .scale,
                keyframes: scaleKept.map { index in
                    try TransformKeyframe(
                        time: keyframes[index].time,
                        value: keyframes[index].scale
                    )
                }
            )
            tracks.append(scaleTrack)
        }
        let animation = try ClipAnimation(tracks: tracks)
        return TextTrackingResult(
            animation: animation,
            keyframeCount: xKept.count,
            trackedSamples: samples.reduce(0) { $0 + ($1.isLost ? 0 : 1) },
            lostSamples: samples.reduce(0) { $0 + ($1.isLost ? 1 : 0) }
        )
    }

    private static func replacedProperties(
        options: TextTrackingOptions
    ) -> Set<ClipTransformProperty> {
        var properties: Set<ClipTransformProperty> = [.positionX, .positionY]
        if options.followScale > 0 {
            properties.insert(.scale)
        }
        return properties
    }

    private static func validate(
        timing: TextTrackingTiming,
        options: TextTrackingOptions
    ) throws {
        guard timing.speed.isFinite, timing.speed > 0,
              timing.clipDuration >= .zero,
              timing.destinationOffset >= .zero,
              timing.sourceStart >= .zero
        else {
            throw TextTrackingError.invalidTiming
        }
        guard options.smoothingRadius >= 0,
              options.simplifyTolerance.isFinite, options.simplifyTolerance >= 0,
              options.followScale.isFinite, (0...1).contains(options.followScale),
              options.maxScaleRatio.isFinite, options.maxScaleRatio >= 1,
              options.keyframeDenominator > 0
        else {
            throw TextTrackingError.invalidOptions
        }
    }

    private static func quantize(
        _ seconds: Double,
        duration: RationalTime,
        denominator: Int64
    ) throws -> RationalTime {
        let clamped = min(max(seconds, 0), duration.renderSeconds)
        let num = Int64((clamped * Double(denominator)).rounded())
        let quantized = try RationalTime(num: num, den: denominator)
        if quantized > duration {
            return duration
        }
        return quantized
    }

    /// Keeps the first and last points plus any point whose value deviates
    /// from the interpolated line by more than `tolerance`. Value error is
    /// measured in frame fractions, which is what viewers actually see.
    static func keptIndices(
        _ points: [(time: Double, value: Double)],
        tolerance: Double
    ) -> [Int] {
        guard points.count > 2, tolerance > 0 else {
            return Array(points.indices)
        }
        var keep = Set<Int>([0, points.count - 1])
        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (lower, upper) = stack.popLast() {
            guard upper - lower > 1 else { continue }
            let start = points[lower]
            let end = points[upper]
            let span = end.time - start.time
            var worstIndex = -1
            var worstError = tolerance
            for index in (lower + 1)..<upper {
                let point = points[index]
                let fraction = span > 0 ? (point.time - start.time) / span : 0
                let expected = start.value + (end.value - start.value) * fraction
                let error = abs(point.value - expected)
                if error > worstError {
                    worstError = error
                    worstIndex = index
                }
            }
            if worstIndex >= 0 {
                keep.insert(worstIndex)
                stack.append((lower, worstIndex))
                stack.append((worstIndex, upper))
            }
        }
        return keep.sorted()
    }
}

/// The video window a text clip should follow, resolved purely from timeline
/// data so both the UI and headless callers pick the same target.
public struct TextTrackingTarget: Hashable, Sendable {
    public let videoClipID: ClipID
    public let sourceRange: TimeRange
    public let destinationOffset: RationalTime
    public let clipDuration: RationalTime
    public let speed: Double

    public init(
        videoClipID: ClipID,
        sourceRange: TimeRange,
        destinationOffset: RationalTime,
        clipDuration: RationalTime,
        speed: Double
    ) {
        self.videoClipID = videoClipID
        self.sourceRange = sourceRange
        self.destinationOffset = destinationOffset
        self.clipDuration = clipDuration
        self.speed = speed
    }

    public var timing: TextTrackingTiming {
        TextTrackingTiming(
            sourceStart: sourceRange.start,
            destinationOffset: destinationOffset,
            clipDuration: clipDuration,
            speed: speed
        )
    }
}

/// Picks the video clip under a text clip with the largest destination
/// overlap. Text clips never overlap on their own track, so the candidate is
/// always on another video track.
public enum TextTrackingTargetResolver {
    public static func resolve(
        textClipID: ClipID,
        tracks: [Track],
        availableAssetIDs: Set<AssetID>
    ) -> TextTrackingTarget? {
        let allClips = tracks.flatMap(\.clips)
        guard let textClip = allClips.first(where: { $0.id == textClipID }),
              textClip.sourceKind == .text
        else {
            return nil
        }
        var best: (clip: Clip, overlap: TimeRange)?
        for track in tracks where track.kind == .video {
            for clip in track.clips
            where clip.id != textClip.id
                && clip.sourceKind == .video
                && availableAssetIDs.contains(clip.assetID) {
                let start = max(clip.destRange.start, textClip.destRange.start)
                let end = min(clip.destRange.end, textClip.destRange.end)
                guard start < end,
                      let overlap = try? TimeRange(start: start, end: end),
                      overlap.duration > .zero
                else {
                    continue
                }
                if let current = best, current.overlap.duration >= overlap.duration {
                    continue
                }
                best = (clip, overlap)
            }
        }
        guard let (clip, overlap) = best else {
            return nil
        }
        guard
            let destinationOffset = try? overlap.start - textClip.destRange.start,
            let sourceOffset = try? clip.speed.sourceDuration(
                forDestination: overlap.start - clip.destRange.start
            ),
            let overlapSourceDuration = try? clip.speed.sourceDuration(
                forDestination: overlap.duration
            ),
            let sourceStart = try? clip.sourceRange.start + sourceOffset,
            let sourceEnd = try? sourceStart + overlapSourceDuration,
            let sourceRange = try? TimeRange(start: sourceStart, end: sourceEnd)
        else {
            return nil
        }
        let speed = Double(clip.speed.num) / Double(clip.speed.den)
        return TextTrackingTarget(
            videoClipID: clip.id,
            sourceRange: sourceRange,
            destinationOffset: destinationOffset,
            clipDuration: textClip.destRange.duration,
            speed: speed
        )
    }
}

// swiftlint:enable file_length type_body_length function_body_length cyclomatic_complexity identifier_name
