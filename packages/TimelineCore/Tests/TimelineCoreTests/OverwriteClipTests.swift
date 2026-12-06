import Testing
import TimelineCore

@Suite("Overwrite clip")
struct OverwriteClipTests {
    @Test("replaces a whole clip")
    func replacesWholeClip() throws {
        let project = try makeEditProject()
        let newID = try editNewClipID()

        let result = try project.overwritingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 10),
            destRange: editRange(0, 10),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: newID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 2)
        #expect(clips[0].id == newID)
        #expect(clips[0].destRange == (try editRange(0, 10)))
        #expect(clips[1].id == (try editSecondClipID()))
        #expect(clips[1].destRange == (try editRange(20, 30)))
    }

    @Test("trims the start of a clip")
    func trimsClipStart() throws {
        let project = try makeEditProject()
        let newID = try editNewClipID()

        let result = try project.overwritingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 4),
            destRange: editRange(0, 4),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: newID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[0].id == newID)
        #expect(clips[0].destRange == (try editRange(0, 4)))
        #expect(clips[1].id == (try editFirstClipID()))
        #expect(clips[1].destRange == (try editRange(4, 10)))
        #expect(clips[1].sourceRange == (try editRange(104, 110)))
    }

    @Test("trims the end of a clip")
    func trimsClipEnd() throws {
        let project = try makeEditProject()
        let newID = try editNewClipID()

        let result = try project.overwritingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 4),
            destRange: editRange(6, 10),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: newID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].destRange == (try editRange(0, 6)))
        #expect(clips[0].sourceRange == (try editRange(100, 106)))
        #expect(clips[1].id == newID)
        #expect(clips[1].destRange == (try editRange(6, 10)))
    }

    @Test("splits a clip when overwriting its middle")
    func splitsClipMiddle() throws {
        let project = try makeEditProject()
        let newID = try editNewClipID()

        let result = try project.overwritingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 4),
            destRange: editRange(3, 7),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: newID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 4)
        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].destRange == (try editRange(0, 3)))
        #expect(clips[0].sourceRange == (try editRange(100, 103)))
        #expect(clips[1].id == newID)
        #expect(clips[1].destRange == (try editRange(3, 7)))
        #expect(clips[2].id != (try editFirstClipID()))
        #expect(clips[2].id != newID)
        #expect(clips[2].destRange == (try editRange(7, 10)))
        #expect(clips[2].sourceRange == (try editRange(107, 110)))
        #expect(Set(clips.map(\.id)).count == 4)
    }

    @Test("overwrites across clips and a gap")
    func overwritesAcrossClipsAndGap() throws {
        let project = try makeEditProject()
        let newID = try editNewClipID()

        let result = try project.overwritingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 20),
            destRange: editRange(5, 25),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: newID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].destRange == (try editRange(0, 5)))
        #expect(clips[0].sourceRange == (try editRange(100, 105)))
        #expect(clips[1].id == newID)
        #expect(clips[1].destRange == (try editRange(5, 25)))
        #expect(clips[2].id == (try editSecondClipID()))
        #expect(clips[2].destRange == (try editRange(25, 30)))
        #expect(clips[2].sourceRange == (try editRange(205, 210)))
    }

    @Test("appends a clip after the last clip")
    func appendsAfterLastClip() throws {
        let project = try makeEditProject()
        let newID = try editNewClipID()

        let result = try project.overwritingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 2),
            destRange: editRange(35, 37),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: newID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[2].id == newID)
        #expect(clips[2].destRange == (try editRange(35, 37)))
    }

    @Test("rejects mismatched durations")
    func rejectsDurationMismatch() throws {
        let project = try makeEditProject()

        #expect(throws: TimelineEditError.invalidClip(.clipDurationMismatch)) {
            _ = try project.overwritingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 5),
                destRange: editRange(5, 8),
                in: editSequenceID(),
                track: editVideoTrackID()
            )
        }
    }

    @Test("rejects an empty source range")
    func rejectsEmptySourceRange() throws {
        let project = try makeEditProject()

        #expect(throws: TimelineEditError.invalidClip(.emptySourceRange)) {
            _ = try project.overwritingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(2, 2),
                destRange: editRange(2, 2),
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
            _ = try project.overwritingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                destRange: editRange(5, 7),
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
            _ = try project.overwritingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                destRange: editRange(5, 7),
                in: editSequenceID(),
                track: missing
            )
        }
    }
}
