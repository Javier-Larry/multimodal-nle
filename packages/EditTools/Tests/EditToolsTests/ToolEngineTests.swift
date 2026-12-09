import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine")
struct ToolEngineTests {
    @Test("insert applies atomically and reports created clip IDs")
    func insertsClip() throws {
        var engine = ToolEngine(project: try makeProject())
        let call = try decodeCall("""
        {
          "tool": "insert_clip",
          "arguments": {
            "sequence_id": "\(sequenceUUID)",
            "track_id": "\(videoTrackUUID)",
            "asset_id": "\(assetUUID)",
            "source_range": {
              "start": { "num": 0, "den": 1 },
              "end": { "num": 2, "den": 1 }
            },
            "destination": { "num": 4, "den": 1 }
          },
          "expected_timeline_version": 0
        }
        """)

        let result = engine.apply(call)

        #expect(result.isOK)
        #expect(result.timelineVersion == 1)
        #expect(engine.timelineVersion == 1)
        #expect(try videoClipIDs(in: engine.project).count == 4)
        let ids = try #require(result.result?.objectValue?["clip_ids"]?.arrayValue)
        #expect(ids.count == 1)
    }

    @Test("a version mismatch is rejected without touching the document")
    func rejectsVersionConflict() throws {
        var engine = ToolEngine(project: try makeProject(), timelineVersion: 3)
        let before = engine.project

        let result = engine.apply(
            ToolCall(
                invocation: .rippleDelete(
                    RippleDeleteArgs(
                        sequenceID: sequenceID,
                        trackID: videoTrackID,
                        range: try range(0, 1)
                    )
                ),
                expectedTimelineVersion: 2
            )
        )

        #expect(!result.isOK)
        #expect(result.error?.code == .versionConflict)
        #expect(result.timelineVersion == 3)
        #expect(engine.project == before)
    }

    @Test("invalid arguments return invalid_argument")
    func rejectsInvalidArguments() throws {
        var engine = ToolEngine(project: try makeProject())
        let result = engine.apply(callJSON: Data("""
        {
          "tool": "insert_clip",
          "arguments": {
            "sequence_id": "\(sequenceUUID)",
            "track_id": "\(videoTrackUUID)",
            "asset_id": "\(assetUUID)",
            "source_range": {
              "start": { "num": 0, "den": 0 },
              "end": { "num": 2, "den": 1 }
            },
            "destination": { "num": 4, "den": 1 }
          },
          "expected_timeline_version": 0
        }
        """.utf8))

        #expect(!result.isOK)
        #expect(result.error?.code == .invalidArgument)
        #expect(engine.timelineVersion == 0)
    }

    @Test("locked tracks return invariant_violation")
    func rejectsLockedTrack() throws {
        let locked = try makeProject().updatingTrack(
            videoTrackID,
            in: sequenceID,
            isLocked: true
        )
        var engine = ToolEngine(project: locked)

        let result = engine.apply(
            ToolCall(
                invocation: .rippleDelete(
                    RippleDeleteArgs(
                        sequenceID: sequenceID,
                        trackID: videoTrackID,
                        range: try range(0, 1)
                    )
                ),
                expectedTimelineVersion: 0
            )
        )

        #expect(!result.isOK)
        #expect(result.error?.code == .invariantViolation)
        #expect(result.timelineVersion == 0)
    }

    @Test("a successful plan increments the version once")
    func planCommitsOnce() throws {
        var engine = ToolEngine(project: try makeProject())
        let plan = try decodePlan("""
        {
          "plan_id": "\(planUUID)",
          "expected_timeline_version": 0,
          "calls": [
            {
              "tool": "insert_clip",
              "arguments": {
                "sequence_id": "\(sequenceUUID)",
                "track_id": "\(videoTrackUUID)",
                "asset_id": "\(assetUUID)",
                "source_range": {
                  "start": { "num": 0, "den": 1 },
                  "end": { "num": 2, "den": 1 }
                },
                "destination": { "num": 10, "den": 1 }
              }
            },
            {
              "tool": "insert_clip",
              "arguments": {
                "sequence_id": "\(sequenceUUID)",
                "track_id": "\(videoTrackUUID)",
                "asset_id": "\(assetUUID)",
                "source_range": {
                  "start": { "num": 0, "den": 1 },
                  "end": { "num": 2, "den": 1 }
                },
                "destination": { "num": 12, "den": 1 }
              }
            }
          ]
        }
        """)

        let result = engine.apply(plan)

        #expect(result.isOK)
        #expect(result.timelineVersion == 1)
        #expect(try videoClipIDs(in: engine.project).count == 4)
    }

    @Test("a failing plan rolls back every earlier call")
    func planRollsBack() throws {
        var engine = ToolEngine(project: try makeProject())
        let before = engine.project

        let plan = ToolPlan(
            planID: UUID(),
            expectedTimelineVersion: 0,
            invocations: [
                .insertClip(
                    InsertClipArgs(
                        sequenceID: sequenceID,
                        trackID: videoTrackID,
                        assetID: assetID,
                        sourceRange: try range(0, 2),
                        destination: try time(10)
                    )
                ),
                .updateTrack(
                    UpdateTrackArgs(
                        sequenceID: sequenceID,
                        trackID: TrackID(),
                        name: "missing"
                    )
                )
            ]
        )

        let result = engine.apply(plan)

        #expect(!result.isOK)
        #expect(result.error?.code == .notFound)
        #expect(result.timelineVersion == 0)
        #expect(engine.project == before)
        #expect(try videoClipIDs(in: engine.project).count == 2)
    }

    @Test("a read-only plan does not increment the version")
    func readOnlyPlan() throws {
        var engine = ToolEngine(project: try makeProject(), timelineVersion: 2)
        let plan = ToolPlan(
            planID: UUID(),
            expectedTimelineVersion: 2,
            invocations: [.getTimeline(GetTimelineArgs(sequenceID: sequenceID))]
        )

        let result = engine.apply(plan)

        #expect(result.isOK)
        #expect(result.timelineVersion == 2)
        #expect(engine.timelineVersion == 2)
    }

    private func decodeCall(_ json: String) throws -> ToolCall {
        try JSONDecoder().decode(ToolCall.self, from: Data(json.utf8))
    }

    private func decodePlan(_ json: String) throws -> ToolPlan {
        try JSONDecoder().decode(ToolPlan.self, from: Data(json.utf8))
    }
}
