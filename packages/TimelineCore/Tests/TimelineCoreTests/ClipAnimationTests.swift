import Foundation
import Testing
import TimelineCore

private func animationRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func animationProject(clip: Clip) throws -> Project {
    let track = try Track(kind: .video, clips: [clip])
    let sequence = try Sequence(name: "Animation", tracks: [track])
    return try Project(frameRate: rt(30, 1), sequences: [sequence])
}

private func animationClip(in project: Project) throws -> Clip {
    try #require(project.sequences.first?.tracks.first?.clips.first)
}

@Suite("Clip animation")
struct ClipAnimationTests {
    @Test("linear interpolation clamps before the first and after the last keyframe")
    func linearInterpolation() throws {
        let track = try TransformTrack(
            property: .opacity,
            keyframes: [
                try TransformKeyframe(time: .zero, value: 0),
                try TransformKeyframe(time: animationRange(0, 2).duration, value: 1)
            ]
        )

        #expect(track.value(at: .zero) == 0)
        #expect(track.value(at: rt(1, 1)) == 0.5)
        #expect(track.value(at: rt(3, 1)) == 1)
    }

    @Test("easing curves stay normalized")
    func easingCurves() throws {
        let interval = try animationRange(0, 2).duration
        let keyframes: (KeyframeEasing) throws -> TransformTrack = { easing in
            try TransformTrack(
                property: .positionX,
                keyframes: [
                    try TransformKeyframe(time: .zero, value: 0, easing: easing),
                    try TransformKeyframe(time: interval, value: 1)
                ]
            )
        }

        let linear = try keyframes(.linear)
        let easeIn = try keyframes(.easeIn)
        let easeOut = try keyframes(.easeOut)
        let easeInOut = try keyframes(.easeInOut)
        #expect(linear.value(at: rt(1, 1)) == 0.5)
        #expect(easeIn.value(at: rt(1, 1)) == 0.25)
        #expect(easeOut.value(at: rt(1, 1)) == 0.75)
        #expect(easeInOut.value(at: rt(1, 1)) == 0.5)
    }

    @Test("properties without tracks keep the still transform")
    func baseTransformFallback() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(
                            time: animationRange(0, 2).duration,
                            value: 1
                        )
                    ]
                )
            ]
        )
        let base = ClipTransform(scale: 0.5, rotationDegrees: 15)
        let value = animation.transform(
            base: base,
            at: rt(1, 1)
        )

        #expect(value.opacity == 0.5)
        #expect(value.scale == 0.5)
        #expect(value.rotationDegrees == 15)
    }

    @Test("rejects duplicate property tracks")
    func rejectsDuplicateProperties() throws {
        let track = try TransformTrack(
            property: .opacity,
            keyframes: [try TransformKeyframe(time: .zero, value: 1)]
        )
        #expect(throws: TimelineModelError.invalidAnimation) {
            _ = try ClipAnimation(tracks: [track, track])
        }
    }

    @Test("rejects unsorted or duplicate keyframe times")
    func rejectsUnsortedTimes() throws {
        #expect(throws: TimelineModelError.invalidAnimation) {
            _ = try TransformTrack(
                property: .positionX,
                keyframes: [
                    try TransformKeyframe(time: rt(2, 1), value: 0),
                    try TransformKeyframe(time: rt(1, 1), value: 1)
                ]
            )
        }
        #expect(throws: TimelineModelError.invalidAnimation) {
            _ = try TransformTrack(
                property: .positionX,
                keyframes: [
                    try TransformKeyframe(time: rt(1, 1), value: 0),
                    try TransformKeyframe(time: rt(1, 1), value: 1)
                ]
            )
        }
    }

    @Test("rejects values outside a property's range")
    func rejectsInvalidValues() throws {
        #expect(throws: TimelineModelError.invalidAnimation) {
            _ = try TransformTrack(
                property: .opacity,
                keyframes: [try TransformKeyframe(time: .zero, value: 1.5)]
            )
        }
        #expect(throws: TimelineModelError.invalidAnimation) {
            _ = try TransformTrack(
                property: .scale,
                keyframes: [try TransformKeyframe(time: .zero, value: 0)]
            )
        }
    }

    @Test("rejects keyframes beyond the clip duration")
    func rejectsOutsideClip() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(
                            time: rt(5, 1),
                            value: 1
                        )
                    ]
                )
            ]
        )

        #expect(throws: TimelineModelError.invalidAnimation) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: animationRange(0, 4),
                destRange: animationRange(0, 4),
                animation: animation
            )
        }
    }
}

@Suite("Clip animation edits")
struct ClipAnimationEditTests {
    @Test("splitting preserves the animated value at the cut")
    func splitContinuity() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(
                            time: rt(2, 1),
                            value: 1
                        )
                    ]
                )
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: animationRange(0, 4),
            destRange: animationRange(0, 4),
            animation: animation
        )
        let project = try animationProject(clip: clip)

        let result = try project.splittingClip(
            clip.id,
            at: rt(2, 1)
        )
        let clips = try #require(result.sequences.first?.tracks.first?.clips)
        let left = try #require(clips.first?.animation?.tracks.first)
        let right = try #require(clips.last?.animation?.tracks.first)

        #expect(left.value(at: rt(2, 1)) == 1)
        #expect(right.value(at: .zero) == 1)
        #expect(left.keyframes.first?.time == .zero)
        #expect(left.keyframes.last?.time == rt(2, 1))
        #expect(right.keyframes.first?.time == .zero)
    }

    @Test("trimming the head shifts keyframes with the media")
    func trimShiftsAnimation() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(
                            time: rt(4, 1),
                            value: 1
                        )
                    ]
                )
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: animationRange(0, 4),
            destRange: animationRange(0, 4),
            animation: animation
        )
        let project = try animationProject(clip: clip)

        let result = try project.trimmingClip(
            clip.id,
            sourceRange: animationRange(1, 4),
            destRange: animationRange(1, 4)
        )
        let trimmed = try animationClip(in: result)
        let track = try #require(trimmed.animation?.tracks.first)

        #expect(track.value(at: .zero) == 0.25)
        #expect(
            track.value(at: rt(3, 1)) == 1
        )
        #expect(
            track.value(at: rt(3, 2))
                == 0.625
        )
    }

    @Test("clip.transform(atLocalTime:) evaluates the animation")
    func clipEvaluation() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .scale,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 1),
                        try TransformKeyframe(
                            time: rt(2, 1),
                            value: 2
                        )
                    ]
                )
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: animationRange(0, 2),
            destRange: animationRange(0, 2),
            animation: animation
        )

        #expect(clip.transform(atLocalTime: .zero).scale == 1)
        #expect(
            clip.transform(atLocalTime: rt(1, 1)).scale == 1.5
        )
        #expect(
            clip.transform(atLocalTime: rt(2, 1)).scale == 2
        )
    }

    @Test("JSON round-trips animation and omits a missing track")
    func jsonRoundTrip() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(
                            time: .zero,
                            value: 0,
                            easing: .easeInOut
                        ),
                        try TransformKeyframe(
                            time: rt(2, 1),
                            value: 1
                        )
                    ]
                )
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: animationRange(0, 2),
            destRange: animationRange(0, 2),
            animation: animation
        )

        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded == clip)

        let still = try Clip(
            assetID: AssetID(),
            sourceRange: animationRange(0, 2),
            destRange: animationRange(0, 2)
        )
        let stillText = try #require(
            String(data: try JSONEncoder().encode(still), encoding: .utf8)
        )
        #expect(!stillText.contains("\"animation\""))
    }
}
