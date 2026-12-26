// swiftlint:disable cyclomatic_complexity function_body_length
import Foundation
import TimelineCore

public struct MaskTrackingResult: Sendable, Equatable {
    public let keyframes: [MaskKeyframe]
    public let trackedSamples: Int
    public let lostSamples: Int
}

/// Translates a static mask polygon along a tracked path and writes ordinary
/// mask keyframes. The seed pose is the mask's current polygon; later
/// keyframes shift every vertex by the tracked centre delta.
public enum MaskTracker {
    public static func keyframes(
        mask: ClipMask,
        samples: [TrackingSample],
        timing: TextTrackingTiming,
        options: TextTrackingOptions = TextTrackingOptions()
    ) throws -> MaskTrackingResult {
        try validate(timing: timing, options: options)
        guard let anchor = samples.first(where: { !$0.isLost }) else {
            throw TextTrackingError.noValidSamples
        }
        let clipDurationSeconds = timing.clipDuration.renderSeconds
        let sourceStart = timing.sourceStart.renderSeconds
        let destinationOffset = timing.destinationOffset.renderSeconds
        let sorted = samples.sorted { $0.time < $1.time }

        struct RawPoint {
            let time: Double
            var centerX: Double
            var centerY: Double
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
                        centerX: lastKnown.centerX,
                        centerY: lastKnown.centerY,
                        isLost: true
                    )
                )
            } else {
                lastKnown = sample
                raw.append(
                    RawPoint(
                        time: destination,
                        centerX: sample.centerX,
                        centerY: sample.centerY,
                        isLost: false
                    )
                )
            }
        }
        guard !raw.isEmpty else {
            throw TextTrackingError.noValidSamples
        }
        raw.sort { $0.time < $1.time }

        let radius = options.smoothingRadius
        var smoothed = raw
        if radius > 0, raw.count > 2 {
            for index in raw.indices {
                let lower = max(raw.startIndex, index - radius)
                let upper = min(raw.endIndex - 1, index + radius)
                var sumX = 0.0
                var sumY = 0.0
                for neighbor in lower...upper {
                    sumX += raw[neighbor].centerX
                    sumY += raw[neighbor].centerY
                }
                let count = Double(upper - lower + 1)
                smoothed[index].centerX = sumX / count
                smoothed[index].centerY = sumY / count
            }
        }
        var heldX = smoothed.first?.centerX ?? anchor.centerX
        var heldY = smoothed.first?.centerY ?? anchor.centerY
        for index in smoothed.indices {
            if smoothed[index].isLost {
                smoothed[index].centerX = heldX
                smoothed[index].centerY = heldY
            } else {
                heldX = smoothed[index].centerX
                heldY = smoothed[index].centerY
            }
        }
        let origin = smoothed.first(where: { !$0.isLost }) ?? smoothed[0]
        let durationSeconds = clipDurationSeconds
        let tolerance = max(options.simplifyTolerance, 0)

        struct Pose {
            let time: RationalTime
            let seconds: Double
            let deltaX: Double
            let deltaY: Double
        }
        var poses: [Pose] = []
        for point in smoothed {
            let seconds = min(max(point.time, 0), durationSeconds)
            guard let time = try? quantize(
                seconds,
                duration: timing.clipDuration,
                denominator: options.keyframeDenominator
            ) else {
                continue
            }
            let deltaX = point.centerX - origin.centerX
            let deltaY = point.centerY - origin.centerY
            if let last = poses.last {
                if time == last.time {
                    poses[poses.count - 1] = Pose(
                        time: time,
                        seconds: last.seconds,
                        deltaX: deltaX,
                        deltaY: deltaY
                    )
                    continue
                }
                guard time > last.time else { continue }
            }
            poses.append(
                Pose(
                    time: time,
                    seconds: seconds,
                    deltaX: deltaX,
                    deltaY: deltaY
                )
            )
        }
        guard !poses.isEmpty else {
            throw TextTrackingError.noValidSamples
        }
        var kept: [Pose] = []
        for (index, pose) in poses.enumerated() {
            let isEndpoint = index == 0 || index == poses.count - 1
            if !isEndpoint, let last = kept.last {
                let distance = hypot(
                    pose.deltaX - last.deltaX,
                    pose.deltaY - last.deltaY
                )
                if distance <= tolerance {
                    continue
                }
            }
            kept.append(pose)
        }
        var keyframes: [MaskKeyframe] = []
        for pose in kept {
            let points = try mask.points.map { point in
                try MaskPoint(
                    x: min(max(point.x + pose.deltaX, 0), 1),
                    y: min(max(point.y + pose.deltaY, 0), 1),
                    inHandle: point.inHandle,
                    outHandle: point.outHandle
                )
            }
            keyframes.append(
                try MaskKeyframe(
                    time: pose.time,
                    points: points,
                    easing: .linear
                )
            )
        }
        return MaskTrackingResult(
            keyframes: keyframes,
            trackedSamples: samples.reduce(0) { $0 + ($1.isLost ? 0 : 1) },
            lostSamples: samples.reduce(0) { $0 + ($1.isLost ? 1 : 0) }
        )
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
}

// swiftlint:enable cyclomatic_complexity function_body_length
