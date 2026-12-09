import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine inspection")
struct ToolEngineInspectionTests {
    @Test("get_timeline is read-only and returns the project")
    func readsTimeline() throws {
        var engine = ToolEngine(project: try makeProject(), timelineVersion: 4)

        let result = engine.apply(
            ToolCall(
                invocation: .getTimeline(GetTimelineArgs(sequenceID: sequenceID)),
                expectedTimelineVersion: 0
            )
        )

        #expect(result.isOK)
        #expect(result.timelineVersion == 4)
        #expect(engine.timelineVersion == 4)
        #expect(result.result?.objectValue?["project"] != nil)
        #expect(result.result?.objectValue?["sequence"] != nil)
    }

    @Test("split reports the freshly created right-hand clip")
    func splitReportsNewID() throws {
        var engine = ToolEngine(project: try makeProject())
        let firstID = try #require(try videoClipIDs(in: engine.project).first)

        let result = engine.apply(
            ToolCall(
                invocation: .splitClip(
                    SplitClipArgs(clipID: firstID, splitTime: try time(4))
                ),
                expectedTimelineVersion: 0
            )
        )

        #expect(result.isOK)
        let ids = try #require(result.result?.objectValue?["clip_ids"]?.arrayValue)
        #expect(ids.count == 1)
        #expect(ids.first?.stringValue != firstID.description)
    }

    @Test("track tools create, update, and remove tracks")
    func trackLifecycle() throws {
        var engine = ToolEngine(project: try makeProject())

        let added = engine.apply(
            ToolCall(
                invocation: .addTrack(
                    AddTrackArgs(sequenceID: sequenceID, kind: .video, name: "Overlay")
                ),
                expectedTimelineVersion: 0
            )
        )
        #expect(added.isOK)
        let trackIDString = try #require(
            added.result?.objectValue?["track_id"]?.stringValue
        )
        let newTrackID = TrackID(
            rawValue: try #require(UUID(uuidString: trackIDString))
        )

        let updated = engine.apply(
            ToolCall(
                invocation: .updateTrack(
                    UpdateTrackArgs(
                        sequenceID: sequenceID,
                        trackID: newTrackID,
                        isMuted: true
                    )
                ),
                expectedTimelineVersion: 1
            )
        )
        #expect(updated.isOK)
        #expect(engine.project.sequences.first?.tracks.first?.isMuted == true)

        let removed = engine.apply(
            ToolCall(
                invocation: .removeTrack(
                    RemoveTrackArgs(sequenceID: sequenceID, trackID: newTrackID)
                ),
                expectedTimelineVersion: 2
            )
        )
        #expect(removed.isOK)
        #expect(engine.timelineVersion == 3)
    }

    @Test("marker tools round-trip IDs")
    func markerLifecycle() throws {
        var engine = ToolEngine(project: try makeProject())

        let added = engine.apply(
            ToolCall(
                invocation: .addMarker(
                    AddMarkerArgs(
                        sequenceID: sequenceID,
                        time: try time(3),
                        name: "Beat",
                        color: .purple
                    )
                ),
                expectedTimelineVersion: 0
            )
        )
        let markerIDString = try #require(
            added.result?.objectValue?["marker_id"]?.stringValue
        )
        #expect(engine.project.sequences.first?.markers.count == 1)

        let markerID = MarkerID(
            rawValue: try #require(UUID(uuidString: markerIDString))
        )
        let removed = engine.apply(
            ToolCall(
                invocation: .removeMarker(
                    RemoveMarkerArgs(sequenceID: sequenceID, markerID: markerID)
                ),
                expectedTimelineVersion: 1
            )
        )

        #expect(removed.isOK)
        #expect(engine.project.sequences.first?.markers.isEmpty == true)
    }
}
