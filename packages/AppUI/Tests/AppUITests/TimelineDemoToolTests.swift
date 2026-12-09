import AppUI
import Testing
import TimelineCore

@MainActor
struct TimelineDemoToolTests {
    @Test("razor splits the clicked clip and undo restores it")
    func razorSplitsClip() throws {
        let model = TimelineDemoModel()
        let originalID = try #require(model.videoClips.first?.id)

        model.splitClip(originalID, at: 2)

        let clips = model.videoClips
        #expect(clips.count == 4)
        #expect(clips[0].id == originalID)
        #expect(clips[0].destRange == range(0, 2))
        #expect(clips[1].destRange == range(2, 4))
        #expect(clips[1].id != originalID)
        #expect(model.canUndo)

        model.undo()

        #expect(model.videoClips.count == 3)
        #expect(model.videoClips.first?.id == originalID)
    }

    @Test("razor at a clip boundary fails without polluting history")
    func razorBoundaryFails() throws {
        let model = TimelineDemoModel()
        let originalID = try #require(model.videoClips.first?.id)

        model.splitClip(originalID, at: 4)

        #expect(model.statusIsError)
        #expect(model.videoClips.count == 3)
        #expect(!model.canUndo)
    }

    @Test("slide moves the clip and keeps its source content")
    func slideMovesClip() throws {
        let model = TimelineDemoModel()
        let originalID = try #require(model.videoClips.first?.id)

        #expect(model.slideSelectedClip(by: 1))

        let clip = try #require(model.videoClips.first)
        #expect(clip.id == originalID)
        #expect(clip.destRange == range(1, 5))
        #expect(clip.sourceRange == range(100, 104))
        #expect(!model.statusIsError)
    }

    @Test("slide into a neighbor fails without an undo entry")
    func slideOverlapFails() {
        let model = TimelineDemoModel()

        #expect(!model.slideSelectedClip(by: 6))

        #expect(model.statusIsError)
        #expect(model.videoClips.first?.destRange == range(0, 4))
        #expect(!model.canUndo)
    }

    @Test("slip shifts the source window and keeps the clip in place")
    func slipShiftsSource() {
        let model = TimelineDemoModel()

        #expect(model.slipSelectedClip(by: 2))

        let clip = model.videoClips[0]
        #expect(clip.destRange == range(0, 4))
        #expect(clip.sourceRange == range(102, 106))
        #expect(!model.statusIsError)
    }

    @Test("markers are added at the edit point and participate in undo")
    func markersUndo() throws {
        let model = TimelineDemoModel()
        model.setEditTime(2)

        model.addMarker(at: model.editTime)

        #expect(model.markers.count == 1)
        #expect(model.markers[0].time == (try RationalTime(num: 2, den: 1)))
        #expect(model.canUndo)

        model.undo()

        #expect(model.markers.isEmpty)
        #expect(model.canRedo)
    }

    @Test("removing markers near the edit point removes all of them")
    func removesMarkersNearEditPoint() {
        let model = TimelineDemoModel()
        model.addMarker(at: 2)
        model.addMarker(at: 2)
        model.addMarker(at: 6)
        #expect(model.markers.count == 3)

        model.removeMarkers(near: 2)

        #expect(model.markers.count == 1)
        #expect(model.markers[0].time == (try? RationalTime(num: 6, den: 1)))
    }

    @Test("track heights clamp to the supported range")
    func trackHeightsClamp() {
        let model = TimelineDemoModel()

        model.setTrackHeight(10, for: model.videoTrackID)
        #expect(model.trackHeight(for: model.videoTrackID) == 44)

        model.setTrackHeight(500, for: model.audioTrackID)
        #expect(model.trackHeight(for: model.audioTrackID) == 140)

        model.setTrackHeight(90, for: model.videoTrackID)
        #expect(model.trackHeight(for: model.videoTrackID) == 90)
    }

    private func range(_ start: Int64, _ end: Int64) -> TimeRange {
        do {
            return try TimeRange(
                start: RationalTime(num: start, den: 1),
                end: RationalTime(num: end, den: 1)
            )
        } catch {
            preconditionFailure("Invalid test fixture range: \(error)")
        }
    }
}
