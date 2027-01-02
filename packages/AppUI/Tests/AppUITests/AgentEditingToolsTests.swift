import AutoEdit
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct AgentEditingToolsTests {
    private func call(
        _ model: TimelineDemoModel,
        _ tool: String,
        _ arguments: [String: Any]
    ) async throws -> NLEToolBridgeResponse {
        let object: [String: Any] = [
            "op": "call",
            "tool": tool,
            "arguments": arguments
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(
            NLEToolBridgeResponse.self,
            from: await model.handleToolBridge(data)
        )
    }

    @Test("built-in editing skills are readable without touching the disk")
    func builtinSkillRead() async throws {
        let model = TimelineDemoModel()
        let response = try await call(
            model, "read_skill", ["name": "subtitle-styling"]
        )
        #expect(response.succeeded)
        #expect(response.isError == false)
        #expect(response.text?.contains("字幕样式") == true)
        #expect(response.text?.contains("add_word_captions") == true)
        let missing = try await call(model, "read_skill", ["name": "no-such-skill"])
        #expect(missing.isError == true)
    }

    @Test("effect presets apply to a clip and can be undone and redone")
    func effectPresetUndo() async throws {
        let model = TimelineDemoModel()
        let presets = try await call(model, "list_effect_presets", [:])
        #expect(presets.text?.contains("cinematic") == true)
        let clip = try #require(model.videoClips.first)
        let applied = try await call(
            model,
            "apply_effect_preset",
            [
                "expected_timeline_version": model.bridgeTimelineVersion,
                "preset_id": "cinematic",
                "clip_id": clip.id.description
            ]
        )
        #expect(applied.succeeded)
        #expect(applied.isError == false)
        #expect(
            model.videoClips.first { $0.id == clip.id }?.effects.count ?? 0 > 1
        )
        let version = model.bridgeTimelineVersion
        let undone = try await call(
            model,
            "undo_timeline",
            ["expected_timeline_version": version]
        )
        #expect(undone.isError == false)
        #expect(model.videoClips.first { $0.id == clip.id }?.effects.isEmpty == true)
        let redone = try await call(
            model,
            "redo_timeline",
            ["expected_timeline_version": model.bridgeTimelineVersion]
        )
        #expect(redone.isError == false)
        #expect(
            model.videoClips.first { $0.id == clip.id }?.effects.isEmpty == false
        )
    }

    @Test("layout and link tools mutate through the versioned commit path")
    func layoutAndLinks() async throws {
        let model = TimelineDemoModel()
        let ids = model.videoClips.prefix(2).map(\.id.description)
        let layout = try await call(
            model,
            "apply_layout",
            [
                "expected_timeline_version": model.bridgeTimelineVersion,
                "clip_ids": ids,
                "preset": "split_vertical",
                "gap": 0.04
            ]
        )
        #expect(layout.isError == false)
        let scales = model.videoClips.prefix(2).map(\.transform.scale)
        #expect(scales.allSatisfy { $0 < 1 })
        let linked = try await call(
            model,
            "manage_clip_links",
            [
                "action": "link",
                "expected_timeline_version": model.bridgeTimelineVersion,
                "clip_ids": ids
            ]
        )
        #expect(linked.isError == false)
        let groupIDs = model.videoClips.prefix(2).map(\.linkGroupID)
        #expect(groupIDs.first != nil)
        #expect(groupIDs[0] == groupIDs[1])
    }

    @Test("word captions require a transcript and report it clearly")
    func wordCaptionsWithoutTranscript() async throws {
        let model = TimelineDemoModel()
        let before = model.project
        let response = try await call(
            model,
            "add_word_captions",
            [
                "expected_timeline_version": model.bridgeTimelineVersion,
                "template": "karaoke"
            ]
        )
        #expect(response.isError == true)
        #expect(model.project == before)
    }
}
