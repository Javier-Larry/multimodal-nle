import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine grade effects")
struct ToolEngineGradeEffectTests {
    @Test("animation keyframes round-trip and clear")
    func animationLifecycle() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let set = apply(
            &engine,
            .setClipAnimation(
                SetClipAnimationArgs(
                    clipID: clipID,
                    animation: AnimationPatch(
                        tracks: [
                            TransformTrackPatch(
                                property: .opacity,
                                keyframes: [
                                    TransformKeyframePatch(
                                        time: try time(0),
                                        value: 0
                                    ),
                                    TransformKeyframePatch(
                                        time: try time(10),
                                        value: 1,
                                        easing: .easeInOut
                                    )
                                ]
                            )
                        ]
                    )
                )
            )
        )
        #expect(set.isOK, "\(String(describing: set.error))")
        let animation = try #require(try firstVideoClip(in: engine.project).animation)
        #expect(animation.tracks.count == 1)
        #expect(animation.tracks.first?.property == .opacity)
        #expect(animation.tracks.first?.keyframes.last?.easing == .easeInOut)

        let cleared = apply(
            &engine,
            .setClipAnimation(
                SetClipAnimationArgs(clipID: clipID, animation: nil)
            )
        )
        #expect(cleared.isOK)
        #expect(try firstVideoClip(in: engine.project).animation == nil)
    }

    @Test("audio patches merge and an empty keyframe list clears automation")
    func audioPatch() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let set = apply(
            &engine,
            .setClipAudio(
                SetClipAudioArgs(
                    clipID: clipID,
                    audio: AudioPatch(
                        gain: 0.4,
                        fadeIn: try time(1),
                        volumeKeyframes: [
                            AudioKeyframePatch(time: try time(0), gain: 1),
                            AudioKeyframePatch(
                                time: try time(10),
                                gain: 0.2,
                                easing: .easeOut
                            )
                        ]
                    )
                )
            )
        )
        #expect(set.isOK, "\(String(describing: set.error))")
        let audio = try firstVideoClip(in: engine.project).audio
        #expect(audio.gain == 0.4)
        #expect(audio.fadeIn == (try time(1)))
        #expect(audio.volumeKeyframes.count == 2)
        #expect(audio.volumeKeyframes.last?.easing == .easeOut)

        let cleared = apply(
            &engine,
            .setClipAudio(
                SetClipAudioArgs(
                    clipID: clipID,
                    audio: AudioPatch(volumeKeyframes: [])
                )
            )
        )
        #expect(cleared.isOK)
        let clearedAudio = try firstVideoClip(in: engine.project).audio
        #expect(clearedAudio.gain == 0.4)
        #expect(clearedAudio.fadeIn == (try time(1)))
        #expect(clearedAudio.volumeKeyframes.isEmpty)
    }

    @Test("color patches merge and reject out-of-range values")
    func colorPatch() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let set = apply(
            &engine,
            .setClipColor(
                SetClipColorArgs(
                    clipID: clipID,
                    color: ColorPatch(
                        exposure: 0.5,
                        saturation: 1.2,
                        lift: try ColorGradeRGB(
                            red: 0,
                            green: 0,
                            blue: 0.1
                        ),
                        gain: try ColorGradeRGB(
                            red: 1.1,
                            green: 1,
                            blue: 0.9
                        )
                    )
                )
            )
        )
        #expect(set.isOK)
        let color = try firstVideoClip(in: engine.project).color
        #expect(color.exposure == 0.5)
        #expect(color.saturation == 1.2)
        #expect(color.contrast == 0)
        #expect(abs(color.lift.blue - 0.1) < 0.001)
        #expect(abs(color.gain.red - 1.1) < 0.001)

        let invalid = apply(
            &engine,
            .setClipColor(
                SetClipColorArgs(
                    clipID: clipID,
                    color: ColorPatch(saturation: 3)
                )
            )
        )
        #expect(!invalid.isOK)
        #expect(invalid.error?.code == .invalidArgument)
        #expect(invalid.timelineVersion == 1)
    }
}
