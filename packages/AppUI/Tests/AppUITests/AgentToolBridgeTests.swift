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

    @Test("list returns all 85 timeline, media, host and bottom-layer tools")
    func listTools() async throws {
        let model = TimelineDemoModel()
        let response = try decode(
            await model.handleToolBridge(try requestData(["op": "list"]))
        )
        #expect(response.succeeded)
        #expect(response.tools?.count == 85)
        #expect(response.tools?.contains { $0.name == "insert_text_clip" } == true)
        #expect(response.tools?.contains { $0.name == "measure_loudness" } == true)
        #expect(response.tools?.contains { $0.name == "apply_3d_text" } == true)
        #expect(response.tools?.contains { $0.name == "manage_project" } == true)
        #expect(response.tools?.contains { $0.name == "apply_layout" } == true)
        #expect(response.tools?.contains { $0.name == "manage_skills" } == true)
        #expect(response.tools?.contains { $0.name == "undo_timeline" } == true)
        #expect(response.tools?.contains { $0.name == "add_lottie_overlay" } == true)
        #expect(response.tools?.contains { $0.name == "add_word_captions" } == true)
        #expect(response.tools?.contains { $0.name == "get_multicam" } == true)
        #expect(response.tools?.contains { $0.name == "manage_multicam" } == true)
        #expect(response.tools?.contains { $0.name == "change_cam" } == true)
        #expect(response.tools?.contains { $0.name == "search_media" } == true)
        #expect(response.tools?.contains { $0.name == "organize_media" } == true)
        #expect(response.tools?.contains { $0.name == "export_project_package" } == true)
        #expect(response.tools?.contains { $0.name == "import_project_package" } == true)
        #expect(response.tools?.contains { $0.name == "terminal" } == true)
        #expect(response.tools?.contains { $0.name == "web_search" } == true)
        #expect(response.tools?.contains { $0.name == "export_hdr_timeline" } == true)
        #expect(response.tools?.contains { $0.name == "export_timeline_xml" } == true)
        #expect(response.tools?.contains { $0.name == "render_lottie_file" } == true)
        #expect(response.tools?.contains { $0.name == "denoise_media_audio" } == true)
        #expect(response.tools?.contains { $0.name == "index_media_library" } == true)
        #expect(response.tools?.contains { $0.name == "search_media_library" } == true)
        #expect(response.tools?.contains { $0.name == "get_timeline_transcript" } == true)
        #expect(Set(response.tools?.map(\.name) ?? []).count == 85)
        #expect(response.tools?.contains { $0.name == "add_transcript_captions" } == true)
        #expect(response.tools?.contains { $0.name == "remove_transcript_words" } == true)
        #expect(response.tools?.contains { $0.name == "analyze_audio_sync" } == true)
        #expect(response.tools?.contains { $0.name == "diarize_timeline" } == true)
        #expect(response.tools?.contains { $0.name == "denoise_and_apply_clip" } == true)
        #expect(response.text?.contains("get_timeline") == true)
        #expect(response.text?.contains("允许联网工具") == true)
        #expect(model.canUndo == false)
    }

    @Test("bottom-layer tools refuse output paths outside the project directory")
    func bottomLayerSandbox() async throws {
        let model = TimelineDemoModel()
        let before = model.project
        let response = try decode(
            await model.handleToolBridge(
                try requestData([
                    "op": "call",
                    "tool": "export_timeline_xml",
                    "arguments": ["output_path": "/tmp/escape.fcpxml"]
                ])
            )
        )
        #expect(response.succeeded)
        #expect(response.isError == true)
        #expect(response.text?.contains("工程目录") == true)
        #expect(model.project == before)
        let search = try decode(
            await model.handleToolBridge(
                try requestData([
                    "op": "call",
                    "tool": "search_media_library",
                    "arguments": [:]
                ])
            )
        )
        #expect(search.isError == true)
        #expect(search.text?.contains("query") == true)
    }

    @Test("mutating tool edits the live timeline and can be undone once")
    func mutateAndUndo() async throws {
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
        let response = try decode(await model.handleToolBridge(data))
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
    func staleRejected() async throws {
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
        _ = try decode(await model.handleToolBridge(first))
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
        let response = try decode(await model.handleToolBridge(stale))
        #expect(response.succeeded)
        #expect(response.isError == true)
        #expect(response.text?.contains("version_conflict") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == 2)
    }

    @Test("network host tools stay gated until the user enables them")
    func networkGated() async throws {
        let model = TimelineDemoModel()
        let data = try requestData([
            "op": "call",
            "tool": "web_search",
            "arguments": ["query": "海洋 LUT"]
        ])
        let response = try decode(await model.handleToolBridge(data))
        #expect(response.succeeded)
        #expect(response.isError == true)
        #expect(response.text?.contains("Network tools are disabled") == true)
        #expect(model.bridgeTimelineVersion == 1)
    }

    @Test("media tools are routed through the live media engine")
    func mediaToolRouted() async throws {
        let model = TimelineDemoModel()
        let data = try requestData([
            "op": "call",
            "tool": "measure_loudness",
            "arguments": ["sequence_id": model.sequenceID.description]
        ])
        let response = try decode(await model.handleToolBridge(data))
        #expect(response.succeeded)
        #expect(response.text?.contains("not available in this runtime") == false)
        #expect(model.bridgeTimelineVersion == 1)
    }

    @Test("bridge edits are saved immediately so they survive page and app switches")
    func persistedEdit() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-bridge-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = TimelineDemoModel()
        model.autosaveStore = AutosaveStore(directory: directory)
        model.persistBridgeEdits = true
        let clip = try #require(model.videoClips.first)
        let data = try requestData([
            "op": "call",
            "tool": "set_clip_transform",
            "arguments": [
                "clip_id": clip.id.description,
                "transform": ["position_y": 0.41]
            ]
        ])
        _ = try decode(await model.handleToolBridge(data))
        let loaded = try #require(try model.autosaveStore.load())
        let savedClip = try #require(
            loaded.document.project.sequences
                .flatMap(\.tracks).flatMap(\.clips)
                .first { $0.id == clip.id }
        )
        #expect(savedClip.transform.positionY == 0.41)
        #expect(model.autosavedAt != nil)
    }
}
