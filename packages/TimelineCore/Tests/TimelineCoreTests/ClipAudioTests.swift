import Foundation
import Testing
import TimelineCore

private func audioRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func audioProject(clip: Clip) throws -> Project {
    let track = try Track(kind: .audio, clips: [clip])
    let sequence = try Sequence(name: "Audio", tracks: [track])
    return try Project(frameRate: rt(30, 1), sequences: [sequence])
}

private func audioClips(in project: Project) throws -> [Clip] {
    try #require(project.sequences.first?.tracks.first?.clips)
}

@Suite("Clip audio")
struct ClipAudioTests {
    @Test("unity settings leave the signal untouched")
    func unityGain() throws {
        let settings = ClipAudioSettings.unity
        let duration = try audioRange(0, 4).duration

        #expect(settings.gain(at: .zero, duration: duration) == 1)
        #expect(
            settings.gain(at: rt(2, 1), duration: duration) == 1
        )
    }

    @Test("static gain and fades multiply into the envelope")
    func gainAndFades() throws {
        let settings = try ClipAudioSettings(
            gain: 0.5,
            fadeIn: rt(1, 1),
            fadeOut: rt(1, 1)
        )
        let duration = try audioRange(0, 4).duration

        #expect(settings.gain(at: .zero, duration: duration) == 0)
        #expect(
            settings.gain(at: rt(1, 2), duration: duration) == 0.25
        )
        #expect(settings.gain(at: rt(2, 1), duration: duration) == 0.5)
        #expect(
            settings.gain(at: rt(7, 2), duration: duration) == 0.25
        )
        #expect(settings.gain(at: rt(4, 1), duration: duration) == 0)
    }

    @Test("volume keyframes interpolate and hold at the ends")
    func volumeKeyframes() throws {
        let settings = try ClipAudioSettings(
            volumeKeyframes: [
                try AudioKeyframe(time: .zero, gain: 1),
                try AudioKeyframe(time: rt(2, 1), gain: 0)
            ]
        )
        let duration = try audioRange(0, 4).duration

        #expect(settings.gain(at: .zero, duration: duration) == 1)
        #expect(
            settings.gain(at: rt(1, 1), duration: duration) == 0.5
        )
        #expect(
            settings.gain(at: rt(3, 1), duration: duration) == 0
        )
    }

    @Test("rejects gain, fade, and keyframe values outside their range")
    func rejectsInvalidSettings() throws {
        #expect(throws: TimelineModelError.invalidAudio) {
            _ = try ClipAudioSettings(gain: 1.5)
        }
        #expect(throws: TimelineModelError.invalidAudio) {
            _ = try ClipAudioSettings(fadeIn: try RationalTime(num: -1, den: 1))
        }
        #expect(throws: TimelineModelError.invalidAudio) {
            _ = try ClipAudioSettings(
                volumeKeyframes: [
                    try AudioKeyframe(time: rt(2, 1), gain: 0.5),
                    try AudioKeyframe(time: rt(1, 1), gain: 0.5)
                ]
            )
        }
        #expect(throws: TimelineModelError.invalidAudio) {
            _ = try AudioKeyframe(time: .zero, gain: 1.2)
        }
    }

    @Test("rejects fades or keyframes beyond the clip duration")
    func rejectsOutsideClip() throws {
        let fade = try ClipAudioSettings(
            fadeIn: rt(5, 1)
        )
        #expect(throws: TimelineModelError.invalidAudio) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: audioRange(0, 4),
                destRange: audioRange(0, 4),
                audio: fade
            )
        }

        let keyframed = try ClipAudioSettings(
            volumeKeyframes: [
                try AudioKeyframe(time: rt(5, 1), gain: 0.5)
            ]
        )
        #expect(throws: TimelineModelError.invalidAudio) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: audioRange(0, 4),
                destRange: audioRange(0, 4),
                audio: keyframed
            )
        }
    }

    @Test("splitting keeps fades on their own side of the cut")
    func splitFades() throws {
        let settings = try ClipAudioSettings(
            fadeIn: rt(1, 1),
            fadeOut: rt(1, 1)
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: audioRange(0, 4),
            destRange: audioRange(0, 4),
            audio: settings
        )
        let project = try audioProject(clip: clip)

        let result = try project.splittingClip(
            clip.id,
            at: rt(2, 1)
        )
        let clips = try audioClips(in: result)

        #expect(clips.count == 2)
        #expect(clips[0].audio.fadeIn == rt(1, 1))
        #expect(clips[0].audio.fadeOut == .zero)
        #expect(clips[1].audio.fadeIn == .zero)
        #expect(clips[1].audio.fadeOut == rt(1, 1))
    }

    @Test("trimming the head shortens the fade-in")
    func trimFadeIn() throws {
        let settings = try ClipAudioSettings(
            fadeIn: rt(1, 1),
            fadeOut: rt(1, 1)
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: audioRange(0, 4),
            destRange: audioRange(0, 4),
            audio: settings
        )
        let project = try audioProject(clip: clip)

        let result = try project.trimmingClip(
            clip.id,
            sourceRange: audioRange(1, 4),
            destRange: audioRange(1, 4)
        )
        let trimmed = try #require(try audioClips(in: result).first)

        #expect(trimmed.audio.fadeIn == .zero)
        #expect(trimmed.audio.fadeOut == rt(1, 1))
    }

    @Test("audio automation shifts with a split")
    func splitVolumeKeyframes() throws {
        let settings = try ClipAudioSettings(
            volumeKeyframes: [
                try AudioKeyframe(time: .zero, gain: 1),
                try AudioKeyframe(time: rt(4, 1), gain: 0)
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: audioRange(0, 4),
            destRange: audioRange(0, 4),
            audio: settings
        )
        let project = try audioProject(clip: clip)

        let result = try project.splittingClip(
            clip.id,
            at: rt(2, 1)
        )
        let clips = try audioClips(in: result)
        let left = try #require(clips[0].audio.volumeKeyframes.last)
        let right = try #require(clips[1].audio.volumeKeyframes.first)

        #expect(left.time == rt(2, 1))
        #expect(left.gain == 0.5)
        #expect(right.time == .zero)
        #expect(right.gain == 0.5)
    }

    @Test("JSON omits unity audio and round-trips shaped audio")
    func jsonRoundTrip() throws {
        let settings = try ClipAudioSettings(
            gain: 0.5,
            fadeIn: rt(1, 2),
            fadeOut: rt(1, 4),
            volumeKeyframes: [
                try AudioKeyframe(
                    time: .zero,
                    gain: 1,
                    easing: .easeOut
                ),
                try AudioKeyframe(
                    time: rt(2, 1),
                    gain: 0.5
                )
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: audioRange(0, 2),
            destRange: audioRange(0, 2),
            audio: settings
        )

        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded == clip)

        let unity = try Clip(
            assetID: AssetID(),
            sourceRange: audioRange(0, 2),
            destRange: audioRange(0, 2)
        )
        let text = try #require(
            String(data: try JSONEncoder().encode(unity), encoding: .utf8)
        )
        #expect(!text.contains("\"audio\""))
    }
}
