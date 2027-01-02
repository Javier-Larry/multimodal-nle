import AutoEdit
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct AgentToolBridgeTests {
    private func requestData(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [])
    }

    private func decode(_ data: Data) throws -> NLEToolBridgeResponse {
        try JSONDecoder().decode(NLEToolBridgeResponse.self, from: data)
    }

    @Test("list returns the real timeline tools and server instructions")
    func listTools() throws {
        let model = TimelineDemoModel()
        let response = try decode(model.handleToolBridge(try requestData(["op": "list"])))
        #expect(response.succeeded)
        #expect(response.tools?.count == 29)
        #expect(response.tools?.contains { $0.name == "insert_text_clip" } == true)
        #expect(response.text?.contains("get_timeline") == true)
        #expect(model.canUndo == false)
    }

    @Test("mutating tool edits the live timeline and can be undone once")
    func mutateAndUndo() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        let originalY = clip.transform.positionY
        let data = try requestData([
            "op": "call",
            "tool": "set_clip_transform",
            "arguments": [
                "clip_id": clip.id.description,
                "transform": ["position_y": 0.28]
            ]
        ])
        let response = try decode(model.handleToolBridge(data))
        #expect(response.succeeded)
        #expect(response.isError == false)
        #expect(model.bridgeTimelineVersion == 2)
        let updated = try #require(model.videoClips.first { $0.id == clip.id })
        #expect(updated.transform.positionY == 0.28)
        #expect(model.canUndo)
        model.undo()
        let restored = try #require(model.videoClips.first { $0.id == clip.id })
        #expect(restored.transform.positionY == originalY)
        #expect(model.bridgeTimelineVersion == 2)
    }

    @Test("an explicitly stale version is rejected without changing the project")
    func staleRejected() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        let first = try requestData([
            "op": "call",
            "tool": "set_clip_transform",
            "arguments": [
                "clip_id": clip.id.description,
                "transform": ["position_y": 0.3]
            ]
        ])
        _ = try decode(model.handleToolBridge(first))
        let before = model.project
        let stale = try requestData([
            "op": "call",
            "tool": "set_clip_transform",
            "arguments": [
                "clip_id": clip.id.description,
                "transform": ["position_y": 0.6],
                "expected_timeline_version": 1
            ]
        ])
        let response = try decode(model.handleToolBridge(stale))
        #expect(response.succeeded)
        #expect(response.isError == true)
        #expect(response.text?.contains("version_conflict") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == 2)
    }
}
