import Foundation
import Testing
import TimelineCore

private func motionRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func motionSpeed(_ num: Int64, _ den: Int64) -> ClipSpeed {
    spd(num, den)
}

private func motionProject(clip: Clip, isLocked: Bool = false) throws -> Project {
    let track = try Track(kind: .video, isLocked: isLocked, clips: [clip])
    let sequence = try Sequence(name: "Motion", tracks: [track])
    return try Project(frameRate: rt(30, 1), sequences: [sequence])
}

private func motionClip(in project: Project) throws -> Clip {
    try #require(project.sequences.first?.tracks.first?.clips.first)
}

@Suite("Clip motion editing")
struct ClipMotionEditingTests {
    @Test("transform, animation, audio, and transition setters are independent")
    func setters() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4)
        )
        let neighbor = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(4, 8),
            destRange: motionRange(4, 8)
        )
        let track = try Track(kind: .video, clips: [clip, neighbor])
        let project = try Project(
            frameRate: rt(30, 1),
            sequences: [try Sequence(name: "Setters", tracks: [track])]
        )

        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(time: rt(4, 1), value: 1)
                    ]
                )
            ]
        )
        let audio = try ClipAudioSettings(gain: 0.5)
        let transform = ClipTransform(positionX: 0.25, scale: 1.5)
        let transition = try Transition(
            kind: .wipe,
            duration: rt(1, 1)
        )

        let withAnimation = try project.settingClipAnimation(clip.id, animation: animation)
        let withAudio = try withAnimation.settingClipAudio(clip.id, audio: audio)
        let withTransform = try withAudio.settingClipTransform(clip.id, transform: transform)
        let withTransition = try withTransform.settingClipTransition(
            clip.id,
            transition: transition
        )

        let updated = try motionClip(in: withTransition)
        #expect(updated.animation == animation)
        #expect(updated.audio == audio)
        #expect(updated.transform == transform)
        #expect(updated.transitionOut == transition)

        let untouched = try #require(withTransition.sequences[0].tracks[0].clips.last)
        #expect(untouched.animation == nil)
        #expect(untouched.audio == .unity)
        #expect(untouched.transform == .identity)
        #expect(untouched.transitionOut == nil)
    }

    @Test("blend mode is independent from the other render setters")
    func blendModeSetter() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4)
        )
        let project = try motionProject(clip: clip)

        let updated = try project.settingClipBlendMode(clip.id, blendMode: .screen)

        #expect(try motionClip(in: updated).blendMode == .screen)
        #expect(try motionClip(in: project).blendMode == .normal)
        #expect(try motionClip(in: updated).transform == .identity)
    }

    @Test("the original project is unchanged after a setter")
    func valueSemantics() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4)
        )
        let project = try motionProject(clip: clip)
        let transform = ClipTransform(scale: 0.5)

        _ = try project.settingClipTransform(clip.id, transform: transform)

        #expect(try motionClip(in: project).transform == .identity)
    }

    @Test("animation keyframes beyond the clip are rejected")
    func rejectsAnimationOutsideClip() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4)
        )
        let project = try motionProject(clip: clip)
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

        #expect(throws: TimelineEditError.invalidClip(.invalidAnimation)) {
            _ = try project.settingClipAnimation(clip.id, animation: animation)
        }
    }

    @Test("a transition on the last clip is rejected")
    func rejectsTransitionOnLastClip() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4)
        )
        let project = try motionProject(clip: clip)
        let transition = try Transition(
            kind: .crossDissolve,
            duration: rt(1, 1)
        )

        #expect(throws: TimelineEditError.invalidClip(.invalidTransition)) {
            _ = try project.settingClipTransition(clip.id, transition: transition)
        }
    }

    @Test("settlers reject a locked track")
    func rejectsLockedTrack() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4)
        )
        let project = try motionProject(clip: clip, isLocked: true)

        #expect(throws: TimelineEditError.trackLocked(project.sequences[0].tracks[0].id)) {
            _ = try project.settingClipTransform(
                clip.id,
                transform: ClipTransform(scale: 0.5)
            )
        }
    }

    @Test("speed changes rescale volume automation and fades")
    func speedScalesAudio() throws {
        let settings = try ClipAudioSettings(
            fadeIn: rt(2, 1),
            fadeOut: rt(1, 1),
            volumeKeyframes: [
                try AudioKeyframe(time: .zero, gain: 1),
                try AudioKeyframe(time: rt(4, 1), gain: 0)
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4),
            audio: settings
        )
        let project = try motionProject(clip: clip)

        let result = try project.settingClipSpeed(clip.id, to: motionSpeed(2, 1))
        let updated = try motionClip(in: result)

        #expect(updated.destRange == (try? motionRange(0, 2)))
        #expect(updated.audio.fadeIn == rt(1, 1))
        #expect(updated.audio.fadeOut == rt(1, 2))
        #expect(
            updated.audio.volumeKeyframes.last?.time
                == rt(2, 1)
        )
        #expect(updated.audio.volumeKeyframes.last?.gain == 0)
    }

    @Test("speed change preserves the animated value at the same media time")
    func speedKeepsAnimationShape() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(time: rt(4, 1), value: 1)
                    ]
                )
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4),
            animation: animation
        )
        let project = try motionProject(clip: clip)

        let result = try project.settingClipSpeed(clip.id, to: motionSpeed(2, 1))
        let updated = try motionClip(in: result)

        #expect(
            updated.transform(atLocalTime: .zero).opacity == 0
        )
        #expect(
            updated.transform(atLocalTime: rt(2, 1)).opacity == 1
        )
        #expect(
            updated.transform(atLocalTime: rt(1, 1)).opacity == 0.5
        )
    }

    @Test("trimming a speed-scaled clip maps the source offset exactly")
    func trimsAtSpeed() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 2),
            speed: motionSpeed(2, 1)
        )
        let project = try motionProject(clip: clip)

        let result = try project.trimmingClip(
            clip.id,
            sourceRange: motionRange(1, 3),
            destRange: try TimeRange(
                start: rt(1, 2),
                end: rt(3, 2)
            )
        )
        let trimmed = try motionClip(in: result)

        #expect(trimmed.speed == motionSpeed(2, 1))
        #expect(trimmed.sourceRange == (try? motionRange(1, 3)))
        #expect(trimmed.destRange.duration == rt(1, 1))
    }

    @Test("slip changes only the source window and keeps motion")
    func slipKeepsMotion() throws {
        let settings = try ClipAudioSettings(gain: 0.5)
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 4),
            transform: ClipTransform(scale: 0.5),
            audio: settings
        )
        let project = try motionProject(clip: clip)

        let result = try project.slippingClip(
            clip.id,
            by: rt(2, 1),
            within: motionRange(0, 10)
        )
        let slipped = try motionClip(in: result)

        #expect(slipped.sourceRange.start == rt(2, 1))
        #expect(slipped.transform == ClipTransform(scale: 0.5))
        #expect(slipped.audio == settings)
    }
}
