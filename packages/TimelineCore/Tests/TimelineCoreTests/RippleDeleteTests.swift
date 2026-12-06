import Testing
import TimelineCore

@Suite("Ripple delete")
struct RippleDeleteTests {
    @Test("removes a whole clip and closes the gap")
    func removesWholeClip() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(0, 10),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 1)
        #expect(clips[0].id == (try editSecondClipID()))
        #expect(clips[0].destRange == (try editRange(10, 20)))
        #expect(clips[0].sourceRange == (try editRange(200, 210)))
    }

    @Test("trims the start of a clip")
    func trimsClipStart() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(0, 4),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 2)
        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].destRange == (try editRange(0, 6)))
        #expect(clips[0].sourceRange == (try editRange(104, 110)))
        #expect(clips[1].destRange == (try editRange(16, 26)))
    }

    @Test("trims the end of a clip")
    func trimsClipEnd() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(6, 10),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 2)
        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].destRange == (try editRange(0, 6)))
        #expect(clips[0].sourceRange == (try editRange(100, 106)))
        #expect(clips[1].destRange == (try editRange(16, 26)))
    }

    @Test("splits a clip and joins the remainders")
    func splitsClipMiddle() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(3, 7),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].destRange == (try editRange(0, 3)))
        #expect(clips[0].sourceRange == (try editRange(100, 103)))
        #expect(clips[1].id != (try editFirstClipID()))
        #expect(clips[1].destRange == (try editRange(3, 6)))
        #expect(clips[1].sourceRange == (try editRange(107, 110)))
        #expect(clips[2].destRange == (try editRange(16, 26)))
        #expect(Set(clips.map(\.id)).count == 3)
    }

    @Test("removes a gap without touching clips")
    func removesGapOnly() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(10, 15),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 2)
        #expect(clips[0].destRange == (try editRange(0, 10)))
        #expect(clips[1].destRange == (try editRange(15, 25)))
    }

    @Test("removes a range across a clip and a gap")
    func removesAcrossClipAndGap() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(5, 25),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 2)
        #expect(clips[0].destRange == (try editRange(0, 5)))
        #expect(clips[0].sourceRange == (try editRange(100, 105)))
        #expect(clips[1].id == (try editSecondClipID()))
        #expect(clips[1].destRange == (try editRange(5, 10)))
        #expect(clips[1].sourceRange == (try editRange(205, 210)))
    }

    @Test("leaves other tracks untouched")
    func leavesOtherTracksUntouched() throws {
        let project = try makeEditProject()

        let result = try project.rippleDeletingRange(
            editRange(3, 7),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let audio = try editAudioClips(in: result)
        #expect(audio.count == 1)
        #expect(audio[0].destRange == (try editRange(0, 10)))
    }

    @Test("rejects an empty range")
    func rejectsEmptyRange() throws {
        let project = try makeEditProject()

        #expect(throws: TimelineEditError.emptyRange) {
            _ = try project.rippleDeletingRange(
                editRange(5, 5),
                in: editSequenceID(),
                track: editVideoTrackID()
            )
        }
    }

    @Test("rejects a missing sequence")
    func rejectsMissingSequence() throws {
        let project = try makeEditProject()
        let missing = SequenceID()

        #expect(throws: TimelineEditError.sequenceNotFound(missing)) {
            _ = try project.rippleDeletingRange(
                editRange(0, 5),
                in: missing,
                track: editVideoTrackID()
            )
        }
    }

    @Test("rejects a missing track")
    func rejectsMissingTrack() throws {
        let project = try makeEditProject()
        let missing = TrackID()

        #expect(throws: TimelineEditError.trackNotFound(missing)) {
            _ = try project.rippleDeletingRange(
                editRange(0, 5),
                in: editSequenceID(),
                track: missing
            )
        }
    }
}
