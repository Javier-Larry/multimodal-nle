import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("NLE tool bridge")
struct NLEToolBridgeTests {
    @Test("bridge exposes the full typed timeline tool catalog")
    func descriptors() throws {
        let tools = NLEToolBridge.descriptors()
        #expect(tools.count == ToolCatalog.all.count)
        #expect(tools.contains { $0.name == "get_timeline" })
        #expect(tools.contains { $0.name == "set_clip_lut" })
        #expect(tools.allSatisfy { tool in
            if case let .object(schema) = tool.inputSchema {
                return schema["type"] == .string("object")
            }
            return false
        })
        #expect(NLEToolBridge.serverInstructions.contains("get_timeline"))
        #expect(NLEToolBridge.serverInstructions.contains("expected_timeline_version"))
        #expect(NLEToolBridge.serverInstructions.contains("mcp__nle__"))
    }

    @Test("list and call requests use the helper wire protocol")
    func wireProtocol() throws {
        let fixture = try makeAgentProject()
        let listData = try JSONEncoder().encode(NLEToolBridgeRequest(operation: "list"))
        let listed = NLEToolBridge.handle(
            listData,
            project: fixture.project,
            timelineVersion: 1,
            sequenceID: fixture.sequenceID
        )
        #expect(listed.response.succeeded)
        #expect(listed.response.tools?.count == ToolCatalog.all.count)
        #expect(listed.response.text == NLEToolBridge.serverInstructions)
        #expect(listed.outcome == nil)

        let callData = try JSONEncoder().encode(NLEToolBridgeRequest(
            operation: "call",
            tool: "get_timeline",
            arguments: .object([:])
        ))
        let called = NLEToolBridge.handle(
            callData,
            project: fixture.project,
            timelineVersion: 1,
            sequenceID: fixture.sequenceID
        )
        #expect(called.response.succeeded)
        #expect(called.response.isError == false)
        let text = try #require(called.response.text)
        #expect(text.contains("timeline_version"))
        #expect(text.contains(fixture.sequenceID.description))
        #expect(called.outcome?.mutated == false)
    }

    @Test("read tools do not mutate while typed editing tools advance version")
    func executeMutating() throws {
        let fixture = try makeAgentProject()
        let read = NLEToolBridge.execute(
            tool: "get_timeline",
            arguments: .object([:]),
            project: fixture.project,
            timelineVersion: 1,
            sequenceID: fixture.sequenceID
        )
        #expect(read.result.isOK)
        #expect(read.mutated == false)
        #expect(read.timelineVersion == 1)
        #expect(read.project == fixture.project)

        let edit = NLEToolBridge.execute(
            tool: "set_clip_transform",
            arguments: .object([
                "clip_id": .string(fixture.firstClipID.description),
                "transform": .object(["position_y": .number(0.32)])
            ]),
            project: fixture.project,
            timelineVersion: 1,
            sequenceID: fixture.sequenceID
        )
        #expect(edit.result.isOK)
        #expect(edit.mutated)
        #expect(edit.timelineVersion == 2)
        let changed = try #require(
            edit.project.sequences
                .flatMap(\.tracks)
                .flatMap(\.clips)
                .first { $0.id == fixture.firstClipID }
        )
        #expect(changed.transform.positionY == 0.32)
        let original = try #require(
            fixture.project.sequences
                .flatMap(\.tracks)
                .flatMap(\.clips)
                .first { $0.id == fixture.firstClipID }
        )
        #expect(original.transform.positionY != 0.32)
    }

    @Test("stale versions and unknown tools fail without changing the project")
    func failures() throws {
        let fixture = try makeAgentProject()
        let stale = NLEToolBridge.execute(
            tool: "set_clip_transform",
            arguments: .object([
                "clip_id": .string(fixture.firstClipID.description),
                "transform": .object(["scale": .number(0.5)]),
                "expected_timeline_version": .integer(99)
            ]),
            project: fixture.project,
            timelineVersion: 2,
            sequenceID: fixture.sequenceID
        )
        #expect(!stale.result.isOK)
        #expect(!stale.mutated)
        #expect(stale.result.error?.code == .versionConflict)
        #expect(stale.project == fixture.project)

        let unknown = NLEToolBridge.execute(
            tool: "delete_everything",
            arguments: .object([:]),
            project: fixture.project,
            timelineVersion: 1,
            sequenceID: fixture.sequenceID
        )
        #expect(!unknown.result.isOK)
        #expect(!unknown.mutated)
        #expect(unknown.result.error?.code == .invalidArgument)
    }
}
