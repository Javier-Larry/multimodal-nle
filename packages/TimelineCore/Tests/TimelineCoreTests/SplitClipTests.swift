import Foundation
import Testing
import TimelineCore

@Suite("Split clip")
struct SplitClipTests {
    @Test("splits a clip in the middle and keeps the left ID")
    func splitsMiddle() throws {
        let project = try makeEditProject()
        let originalID = try editFirstClipID()

        let result = try project.splittingClip(originalID, at: editTime(4))

        let clips = try editVideoClips(in: result)
        #expect(clips.count == 3)
        #expect(clips[0].id == originalID)
        #expect(clips[0].sourceRange == (try editRange(100, 104)))
        #expect(clips[0].destRange == (try editRange(0, 4)))
        #expect(clips[1].id != originalID)
        #expect(clips[1].sourceRange == (try editRange(104, 110)))
        #expect(clips[1].destRange == (try editRange(4, 10)))
        #expect(clips[2].id == (try editSecondClipID()))
        #expect(Set(clips.map(\.id)).count == 3)
    }

    @Test("splits at an exact fractional time")
    func splitsFractionalTime() throws {
        let project = try makeEditProject()

        let result = try project.splittingClip(
            editFirstClipID(),
            at: try RationalTime(num: 9, den: 2)
        )

        let clips = try editVideoClips(in: result)
        #expect(clips[0].destRange == (try editRangeDen(0, 9, den: 2)))
        #expect(clips[1].destRange == (try editRangeDen(9, 20, den: 2)))
        #expect(clips[0].sourceRange == (try editRangeDen(200, 209, den: 2)))
        #expect(clips[1].sourceRange == (try editRangeDen(209, 220, den: 2)))
    }

    @Test("splits an audio clip without touching video")
    func splitsAudioClip() throws {
        let project = try makeEditProject()

        let result = try project.splittingClip(
            ClipID(rawValue: try #require(UUID(uuidString: editAudioClipUUID))),
            at: editTime(5)
        )

        let audio = try editAudioClips(in: result)
        #expect(audio.count == 2)
        #expect(audio[0].destRange == (try editRange(0, 5)))
        #expect(audio[1].destRange == (try editRange(5, 10)))
        #expect(audio[0].sourceRange == (try editRange(0, 5)))
        #expect(audio[1].sourceRange == (try editRange(5, 10)))
        #expect(try editVideoClips(in: result).count == 2)
    }

    @Test("rejects a split at the clip start, end, or outside")
    func rejectsBoundaryAndOutside() throws {
        let project = try makeEditProject()
        let clipID = try editFirstClipID()

        #expect(throws: TimelineEditError.invalidSplitPoint(clipID)) {
            _ = try project.splittingClip(clipID, at: .zero)
        }
        #expect(throws: TimelineEditError.invalidSplitPoint(clipID)) {
            _ = try project.splittingClip(clipID, at: editTime(10))
        }
        #expect(throws: TimelineEditError.invalidSplitPoint(clipID)) {
            _ = try project.splittingClip(clipID, at: editTime(15))
        }
    }

    @Test("rejects an unknown clip")
    func rejectsUnknownClip() throws {
        let project = try makeEditProject()
        let missing = ClipID()

        #expect(throws: TimelineEditError.clipNotFound(missing)) {
            _ = try project.splittingClip(missing, at: editTime(4))
        }
    }

    @Test("preserves sequence markers")
    func preservesMarkers() throws {
        let sequenceID = try editSequenceID()
        let marker = Marker(time: try editTime(3), name: "Beat")
        let project = try makeEditProject().addingMarker(marker, to: sequenceID)

        let result = try project.splittingClip(editFirstClipID(), at: editTime(4))

        #expect(result.sequences.first?.markers == [marker])
    }
}
