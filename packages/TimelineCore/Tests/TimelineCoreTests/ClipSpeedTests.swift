import Foundation
import Testing
import TimelineCore

private func speedRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func speedValue(_ num: Int64, _ den: Int64) -> ClipSpeed {
    spd(num, den)
}

private func speedProject(clips: [Clip]) throws -> Project {
    let track = try Track(kind: .video, clips: clips)
    let sequence = try Sequence(name: "Speed", tracks: [track])
    return try Project(frameRate: rt(30, 1), sequences: [sequence])
}

private func speedClip(_ clips: [Clip], at index: Int) throws -> Clip {
    try #require(clips.indices.contains(index) ? clips[index] : nil)
}

@Suite("Clip speed")
struct ClipSpeedTests {
    @Test("normal speed keeps the durations equal")
    func normalSpeed() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(10, 14)
        )

        #expect(clip.speed == .normal)
        #expect(clip.sourceRange.duration == clip.destRange.duration)
    }

    @Test("double speed halves the destination duration")
    func doubleSpeed() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 2),
            speed: speedValue(2, 1)
        )

        #expect(clip.speed == (speedValue(2, 1)))
        #expect(clip.destRange.duration == (try rt(2, 1)))
    }

    @Test("rejects a destination that does not match the rate")
    func rejectsMismatch() throws {
        #expect(throws: TimelineModelError.clipDurationMismatch) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: speedRange(0, 4),
                destRange: speedRange(0, 4),
                speed: speedValue(2, 1)
            )
        }
    }

    @Test("rejects zero and negative rates")
    func rejectsInvalidRates() throws {
        #expect(throws: TimelineModelError.invalidSpeed) {
            _ = try ClipSpeed(num: 0, den: 1)
        }
        #expect(throws: TimelineModelError.invalidSpeed) {
            _ = try ClipSpeed(num: 1, den: 0)
        }
        #expect(throws: TimelineModelError.invalidSpeed) {
            _ = try ClipSpeed(num: -1, den: 1)
        }
    }

    @Test("keeps fractional durations exact")
    func fractionalRate() throws {
        let speed = try ClipSpeed(num: 3, den: 2)
        let source = try rt(4, 1)

        #expect(
            try speed.destinationDuration(forSource: source)
                == (try rt(8, 3))
        )
        #expect(
            try speed.sourceDuration(forDestination: rt(8, 3))
                == source
        )
    }

    @Test("splitting at speed keeps the source and destination in sync")
    func splitsAtSpeed() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 2),
            speed: speedValue(2, 1)
        )
        let project = try speedProject(clips: [clip])

        let result = try project.splittingClip(clip.id, at: rt(1, 1))
        let clips = try #require(result.sequences.first?.tracks.first?.clips)
        #expect(clips.count == 2)
        #expect(clips[0].sourceRange == (try speedRange(0, 2)))
        #expect(clips[1].sourceRange == (try speedRange(2, 4)))
        #expect(clips[0].speed == speedValue(2, 1))
        #expect(clips[1].speed == speedValue(2, 1))
    }

    @Test("transition duration is validated in timeline time")
    func transitionUsesDestinationTime() throws {
        let transition = try Transition(
            kind: .crossDissolve,
            duration: rt(2, 1)
        )
        let first = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 2),
            speed: speedValue(2, 1),
            transitionOut: transition
        )
        let second = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(4, 8),
            destRange: speedRange(2, 4),
            speed: speedValue(2, 1)
        )

        let track = try Track(kind: .video, clips: [first, second])
        #expect(track.clips.count == 2)

        let tooLong = try Transition(
            kind: .crossDissolve,
            duration: rt(3, 1)
        )
        let invalidFirst = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 2),
            speed: speedValue(2, 1),
            transitionOut: tooLong
        )
        #expect(throws: TimelineModelError.invalidTransition) {
            _ = try Track(kind: .video, clips: [invalidFirst, second])
        }
    }

    @Test("changing speed rewrites the destination and animation timing")
    func changesSpeed() throws {
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(time: speedRange(0, 4).duration, value: 1)
                    ]
                )
            ]
        )
        let audio = try ClipAudioSettings(
            fadeIn: rt(2, 1),
            fadeOut: rt(1, 1)
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 4),
            animation: animation,
            audio: audio
        )
        let project = try speedProject(clips: [clip])

        let result = try project.settingClipSpeed(clip.id, to: speedValue(2, 1))
        let updated = try speedClip(
            try #require(result.sequences.first?.tracks.first?.clips),
            at: 0
        )

        #expect(updated.destRange == (try speedRange(0, 2)))
        #expect(updated.audio.fadeIn == (try rt(1, 1)))
        #expect(updated.audio.fadeOut == (try rt(1, 2)))
        let opacity = try #require(updated.animation?.tracks.first)
        #expect(opacity.keyframes.last?.time == (try rt(2, 1)))
        #expect(opacity.value(at: rt(1, 1)) == 0.5)
        #expect(project.sequences[0].tracks[0].clips[0].speed == .normal)
    }

    @Test("rejects a speed change that overlaps the next clip")
    func rejectsOverlap() throws {
        let first = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 2),
            destRange: speedRange(0, 2)
        )
        let second = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(2, 4),
            destRange: speedRange(2, 4)
        )
        let project = try speedProject(clips: [first, second])

        #expect(throws: TimelineEditError.invalidClip(.overlappingClips)) {
            _ = try project.settingClipSpeed(first.id, to: speedValue(1, 2))
        }
    }

    @Test("JSON omits normal speed and round-trips a rate")
    func jsonRoundTrip() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 2),
            speed: speedValue(2, 1)
        )
        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)

        #expect(decoded == clip)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"speed\""))
        #expect(text.contains("\"num\":2"))
    }

    @Test("normal speed is omitted from JSON")
    func jsonOmitsNormalSpeed() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: speedRange(0, 4),
            destRange: speedRange(0, 4)
        )
        let data = try JSONEncoder().encode(clip)
        let text = try #require(String(data: data, encoding: .utf8))

        #expect(!text.contains("\"speed\""))
    }
}
