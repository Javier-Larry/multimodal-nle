import Foundation
import Testing
import TimelineCore

@Suite("Slide clip")
struct SlideClipTests {
    @Test("moves a clip into a gap and keeps its content")
    func slidesIntoGap() throws {
        let project = try makeEditProject()
        let clipID = try editFirstClipID()

        let result = try project.slidingClip(clipID, to: editTime(5))

        let clips = try editVideoClips(in: result)
        #expect(clips[0].id == clipID)
        #expect(clips[0].destRange == (try editRange(5, 15)))
        #expect(clips[0].sourceRange == (try editRange(100, 110)))
        #expect(clips[0].destRange.duration == (try editRange(100, 110)).duration)
    }

    @Test("slides a later clip to the left")
    func slidesLeft() throws {
        let project = try makeEditProject()
        let clipID = try editSecondClipID()

        let result = try project.slidingClip(clipID, to: editTime(12))

        let clips = try editVideoClips(in: result)
        #expect(clips[1].id == clipID)
        #expect(clips[1].destRange == (try editRange(12, 22)))
        #expect(clips[1].sourceRange == (try editRange(200, 210)))
    }

    @Test("rejects a slide that overlaps a neighbor")
    func rejectsOverlap() throws {
        let project = try makeEditProject()

        #expect(throws: TimelineEditError.invalidClip(.overlappingClips)) {
            _ = try project.slidingClip(editFirstClipID(), to: editTime(15))
        }
    }

    @Test("rejects an unknown clip")
    func rejectsUnknownClip() throws {
        let project = try makeEditProject()
        let missing = ClipID()

        #expect(throws: TimelineEditError.clipNotFound(missing)) {
            _ = try project.slidingClip(missing, to: editTime(5))
        }
    }

    @Test("slides an audio clip without touching video")
    func slidesAudioClip() throws {
        let project = try makeEditProject()
        let audioID = ClipID(rawValue: try #require(UUID(uuidString: editAudioClipUUID)))

        let result = try project.slidingClip(audioID, to: editTime(8))

        #expect(try editAudioClips(in: result)[0].destRange == (try editRange(8, 18)))
        #expect(try editVideoClips(in: result) == (try editVideoClips(in: project)))
    }

    @Test("preserves sequence markers")
    func preservesMarkers() throws {
        let marker = Marker(time: try editTime(3), name: "Beat")
        let project = try makeEditProject().addingMarker(marker, to: editSequenceID())

        let result = try project.slidingClip(editFirstClipID(), to: editTime(5))

        #expect(result.sequences.first?.markers == [marker])
    }
}
