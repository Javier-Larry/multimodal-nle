import Testing
import TimelineCore

@Suite("Insert clip")
struct InsertClipTests {
    @Test("splits a clip at the insertion point and shifts the rest")
    func splitsClipAndShifts() throws {
        let project = try makeEditProject()
        let insertedID = try editNewClipID()
        let source = try editRange(0, 3)

        let result = try project.insertingClip(
            assetID: editSecondAssetID(),
            sourceRange: source,
            at: RationalTime(num: 4, den: 1),
            in: editSequenceID(),
            track: editVideoTrackID(),
            id: insertedID
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 4)

        #expect(clips[0].id == (try editFirstClipID()))
        #expect(clips[0].sourceRange == (try editRange(100, 104)))
        #expect(clips[0].destRange == (try editRange(0, 4)))

        #expect(clips[1].id == insertedID)
        #expect(clips[1].sourceRange == source)
        #expect(clips[1].destRange == (try editRange(4, 7)))

        #expect(clips[2].id != (try editFirstClipID()))
        #expect(clips[2].id != insertedID)
        #expect(clips[2].sourceRange == (try editRange(104, 110)))
        #expect(clips[2].destRange == (try editRange(7, 13)))

        #expect(clips[3].id == (try editSecondClipID()))
        #expect(clips[3].destRange == (try editRange(23, 33)))
        #expect(Set(clips.map(\.id)).count == 4)
    }

    @Test("inserts at a clip boundary")
    func insertsAtBoundary() throws {
        let project = try makeEditProject()

        let result = try project.insertingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 2),
            at: RationalTime(num: 10, den: 1),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[0].destRange == (try editRange(0, 10)))
        #expect(clips[1].destRange == (try editRange(10, 12)))
        #expect(clips[2].destRange == (try editRange(22, 32)))
    }

    @Test("inserts into a gap")
    func insertsIntoGap() throws {
        let project = try makeEditProject()

        let result = try project.insertingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 2),
            at: RationalTime(num: 15, den: 1),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[1].destRange == (try editRange(15, 17)))
        #expect(clips[2].destRange == (try editRange(22, 32)))
    }

    @Test("inserts after the last clip")
    func insertsAfterLastClip() throws {
        let project = try makeEditProject()

        let result = try project.insertingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 2),
            at: RationalTime(num: 40, den: 1),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[2].destRange == (try editRange(40, 42)))
    }

    @Test("leaves other tracks untouched")
    func leavesOtherTracksUntouched() throws {
        let project = try makeEditProject()

        let result = try project.insertingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 2),
            at: RationalTime(num: 15, den: 1),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        let audio = try editAudioClips(in: result)
        #expect(audio.count == 1)
        #expect(audio[0].destRange == (try editRange(0, 10)))
        #expect(audio[0].sourceRange == (try editRange(0, 10)))
    }

    @Test("rejects an empty source range")
    func rejectsEmptySourceRange() throws {
        let project = try makeEditProject()

        #expect(throws: TimelineEditError.invalidClip(.emptySourceRange)) {
            _ = try project.insertingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(2, 2),
                at: RationalTime(num: 15, den: 1),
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
            _ = try project.insertingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                at: RationalTime(num: 15, den: 1),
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
            _ = try project.insertingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                at: RationalTime(num: 15, den: 1),
                in: editSequenceID(),
                track: missing
            )
        }
    }

    @Test("rejects an incoming duplicate clip ID")
    func rejectsDuplicateIncomingID() throws {
        let project = try makeEditProject()
        let duplicate = try editFirstClipID()

        #expect(throws: TimelineEditError.invalidClip(.duplicateClipID(duplicate))) {
            _ = try project.insertingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                at: RationalTime(num: 15, den: 1),
                in: editSequenceID(),
                track: editVideoTrackID(),
                id: duplicate
            )
        }
    }

    @Test("reports arithmetic overflow when a split cannot be represented")
    func reportsArithmeticOverflow() throws {
        let one = try RationalTime(num: 1, den: 1)
        let half = try RationalTime(num: 1, den: 2)
        let tiny = try RationalTime(num: 1, den: Int64.max)
        let almostOne = try RationalTime(num: Int64.max - 1, den: Int64.max)

        let clip = try Clip(
            assetID: editAssetID(),
            sourceRange: TimeRange(start: .zero, end: almostOne),
            destRange: TimeRange(start: tiny, end: one)
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Extreme", tracks: [track])
        let project = try Project(frameRate: RationalTime(num: 24, den: 1), sequences: [sequence])

        #expect(throws: TimelineEditError.arithmeticOverflow) {
            _ = try project.insertingClip(
                assetID: editAssetID(),
                sourceRange: TimeRange(start: .zero, end: one),
                at: half,
                in: sequence.id,
                track: track.id
            )
        }
    }
}
