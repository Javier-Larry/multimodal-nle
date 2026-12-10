import AppUI
import Testing
import TimelineCore

@MainActor
struct TimelineDemoMotionTests {
    @Test("speed changes go through undo and redo")
    func speedUndoRedo() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        let original = clip.destRange
        let speed = try ClipSpeed(num: 2, den: 1)

        model.setSelectedClipSpeed(speed)

        let faster = try #require(model.videoClips.first)
        #expect(faster.speed == speed)
        #expect(faster.destRange.duration == (try? RationalTime(num: 2, den: 1)))
        #expect(model.canUndo)

        model.undo()
        let restored = try #require(model.videoClips.first)
        #expect(restored.destRange == original)
        #expect(restored.speed == .normal)

        model.redo()
        #expect(model.videoClips.first?.speed == speed)
    }

    @Test("animation and audio setters replace one clip only")
    func animationAndAudio() throws {
        let model = TimelineDemoModel()
        let clipID = try #require(model.selectedClipID)
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(
                            time: RationalTime(num: 4, den: 1),
                            value: 1
                        )
                    ]
                )
            ]
        )
        let audio = try ClipAudioSettings(
            gain: 0.5,
            fadeIn: RationalTime(num: 1, den: 2),
            fadeOut: RationalTime(num: 1, den: 2)
        )

        model.setSelectedClipAnimation(animation)
        model.setSelectedClipAudio(audio)

        let updated = try #require(model.allClips.first { $0.id == clipID })
        #expect(updated.animation == animation)
        #expect(updated.audio == audio)
        #expect(model.statusIsError == false)
        #expect(model.canUndo)
    }
}
