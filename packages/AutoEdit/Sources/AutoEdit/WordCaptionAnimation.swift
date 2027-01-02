import Foundation
import TimelineCore

public extension WordCaptionTemplate {
    /// Builds a clip-local animation whose first keyframe sits at zero and
    /// whose last keyframe sits exactly on `duration`. Internal keyframes are
    /// derived as exact rational fractions of the duration, so non-decimal
    /// frame durations keep strictly increasing times without float drift.
    func animation(for duration: RationalTime) throws(TimelineModelError) -> ClipAnimation {
        guard duration > .zero else {
            throw .invalidAnimation
        }
        var tracks: [TransformTrack] = []
        for spec in Self.trackSpecs(for: self) {
            tracks.append(try Self.track(property: spec.property, points: spec.points, duration: duration))
        }
        return try ClipAnimation(tracks: tracks)
    }
}

// MARK: - Keyframe specs

private struct WordKeyframePoint {
    let numerator: Int64
    let denominator: Int64
    let value: Double
    let easing: KeyframeEasing

    static func at(
        _ numerator: Int64,
        _ denominator: Int64,
        value: Double,
        easing: KeyframeEasing = .linear
    ) -> WordKeyframePoint {
        WordKeyframePoint(
            numerator: numerator,
            denominator: denominator,
            value: value,
            easing: easing
        )
    }
}

private struct WordTrackSpec {
    let property: ClipTransformProperty
    let points: [WordKeyframePoint]
}

private extension WordCaptionTemplate {
    static func trackSpecs(for template: WordCaptionTemplate) -> [WordTrackSpec] {
        switch template {
        case .pop:
            return popSpecs
        case .typewriter:
            return typewriterSpecs
        case .karaoke:
            return karaokeSpecs
        case .bounce:
            return bounceSpecs
        case .fade:
            return fadeSpecs
        }
    }

    static var popSpecs: [WordTrackSpec] {
        [
            WordTrackSpec(property: .scale, points: [
                .at(0, 1, value: 0.82, easing: .easeOut),
                .at(1, 4, value: 1.12, easing: .easeInOut),
                .at(1, 1, value: 1.0)
            ]),
            WordTrackSpec(property: .opacity, points: [
                .at(0, 1, value: 0.0, easing: .easeOut),
                .at(1, 4, value: 1.0),
                .at(1, 1, value: 1.0)
            ])
        ]
    }

    static var typewriterSpecs: [WordTrackSpec] {
        [
            WordTrackSpec(property: .positionX, points: [
                .at(0, 1, value: -0.04, easing: .easeOut),
                .at(1, 4, value: 0.0),
                .at(1, 1, value: 0.0)
            ]),
            WordTrackSpec(property: .opacity, points: [
                .at(0, 1, value: 0.0, easing: .easeOut),
                .at(1, 6, value: 1.0),
                .at(1, 1, value: 1.0)
            ])
        ]
    }

    static var karaokeSpecs: [WordTrackSpec] {
        [
            WordTrackSpec(property: .scale, points: [
                .at(0, 1, value: 1.08, easing: .easeOut),
                .at(1, 4, value: 1.0),
                .at(1, 1, value: 1.0)
            ]),
            WordTrackSpec(property: .opacity, points: [
                .at(0, 1, value: 0.35, easing: .easeOut),
                .at(1, 8, value: 1.0),
                .at(1, 1, value: 1.0)
            ])
        ]
    }

    static var bounceSpecs: [WordTrackSpec] {
        [
            WordTrackSpec(property: .positionY, points: [
                .at(0, 1, value: 0.09, easing: .easeOut),
                .at(1, 4, value: -0.025, easing: .easeInOut),
                .at(1, 2, value: 0.0, easing: .easeInOut),
                .at(1, 1, value: 0.0)
            ]),
            WordTrackSpec(property: .scale, points: [
                .at(0, 1, value: 0.90, easing: .easeOut),
                .at(1, 4, value: 1.06, easing: .easeInOut),
                .at(1, 2, value: 1.0),
                .at(1, 1, value: 1.0)
            ]),
            WordTrackSpec(property: .opacity, points: [
                .at(0, 1, value: 0.0, easing: .easeOut),
                .at(1, 8, value: 1.0),
                .at(1, 1, value: 1.0)
            ])
        ]
    }

    static var fadeSpecs: [WordTrackSpec] {
        [
            WordTrackSpec(property: .opacity, points: [
                .at(0, 1, value: 0.0, easing: .easeOut),
                .at(1, 4, value: 1.0),
                .at(1, 1, value: 1.0)
            ])
        ]
    }
}

// MARK: - Track building

private extension WordCaptionTemplate {
    static func track(
        property: ClipTransformProperty,
        points: [WordKeyframePoint],
        duration: RationalTime
    ) throws(TimelineModelError) -> TransformTrack {
        var keyframes: [TransformKeyframe] = []
        keyframes.reserveCapacity(points.count)
        for point in points {
            let time: RationalTime
            if point.numerator <= 0 {
                time = .zero
            } else if point.numerator >= point.denominator {
                time = duration
            } else {
                // An internal keyframe that cannot be placed strictly inside
                // (0, duration) is dropped; the endpoint frames stay exact.
                guard
                    let scaled = scaledTime(point, duration: duration),
                    scaled > .zero,
                    scaled < duration,
                    keyframes.last.map({ scaled > $0.time }) ?? true
                else {
                    continue
                }
                time = scaled
            }
            keyframes.append(
                try TransformKeyframe(time: time, value: point.value, easing: point.easing)
            )
        }
        return try TransformTrack(property: property, keyframes: keyframes)
    }

    static func scaledTime(
        _ point: WordKeyframePoint,
        duration: RationalTime
    ) -> RationalTime? {
        let (numerator, numeratorOverflow) = duration.num.multipliedReportingOverflow(
            by: point.numerator
        )
        let (denominator, denominatorOverflow) = duration.den.multipliedReportingOverflow(
            by: point.denominator
        )
        guard !numeratorOverflow, !denominatorOverflow, denominator > 0, numerator > 0 else {
            return nil
        }
        return try? RationalTime(num: numerator, den: denominator)
    }
}
