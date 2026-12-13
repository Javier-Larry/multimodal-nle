import EditTools
import Foundation
import TimelineCore
import Testing
@testable import AutoEdit

@Suite("Cue sheet")
struct CueResolverTests {
    @Test("names assets, tracks, clips, and shots")
    func entries() throws {
        let fixture = try makeAgentProject()
        let sheet = CueSheet.make(
            project: fixture.project,
            sequenceID: fixture.sequenceID,
            assets: [(id: fixture.assetID, label: "shot.mov")],
            frameRate: try agentTime(30)
        )
        #expect(sheet.entries["a1"]?.identifier == fixture.assetID.description)
        #expect(
            sheet.entries["v1"]?.identifier
                == fixture.project.sequences[0].tracks[0].id.description
        )
        #expect(sheet.entries["c1"]?.identifier == fixture.firstClipID.description)
        #expect(sheet.entries["c2"]?.identifier == fixture.secondClipID.description)
        #expect(sheet.entries["s2"]?.startSeconds == 4)
        #expect(sheet.entries["seq"]?.identifier == fixture.sequenceID.description)
        #expect(sheet.promptDescription.contains("s2: shot 2"))
    }

    @Test("rewrites clip ids, ranges, and times")
    func resolution() throws {
        let fixture = try makeAgentProject()
        let sheet = CueSheet.make(
            project: fixture.project,
            sequenceID: fixture.sequenceID,
            assets: [(id: fixture.assetID, label: "shot.mov")],
            frameRate: try agentTime(30)
        )
        let resolved = try sheet.resolve(
            tool: "ripple_delete",
            arguments: .object([
                "sequence_id": .string("seq"),
                "track_id": .string("v1"),
                "range": .object(["cue": .string("s2")])
            ])
        )
        guard case let .object(fields) = resolved,
              case let .object(rangeFields)? = fields["range"],
              let rangeStart = agentRational(rangeFields["start"]) else {
            Issue.record("range did not resolve to an object: \(resolved)")
            return
        }
        #expect(rangeStart == (try agentTime(4)))
        #expect(fields["sequence_id"] == .string(fixture.sequenceID.description))
        let slid = try sheet.resolve(
            tool: "slide_clip",
            arguments: .object([
                "clip_id": .string("c2"),
                "to": .object(["cue": .string("s1"), "edge": .string("end")])
            ])
        )
        guard case let .object(endFields) = slid,
              case let .object(toFields)? = endFields["to"],
              let slideTarget = agentRational(.object(toFields)) else {
            Issue.record("time did not resolve: \(slid)")
            return
        }
        #expect(slideTarget == (try agentTime(4)))
    }

    @Test("rejects unknown cues as invalid arguments")
    func unknownCue() throws {
        let fixture = try makeAgentProject()
        let sheet = CueSheet.make(
            project: fixture.project,
            sequenceID: fixture.sequenceID,
            assets: [(id: fixture.assetID, label: "shot.mov")],
            frameRate: try agentTime(30)
        )
        do {
            _ = try sheet.resolve(
                tool: "ripple_delete",
                arguments: .object([
                    "sequence_id": .string("seq"),
                    "track_id": .string("v1"),
                    "range": .object(["cue": .string("s9")])
                ])
            )
            Issue.record("expected an invalid argument error")
        } catch let error as ToolError {
            #expect(error.code == .invalidArgument)
            #expect(error.message.contains("s9"))
        }
    }
}
