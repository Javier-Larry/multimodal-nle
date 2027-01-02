import AutoEdit
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct AgentEditingToolsTests { // swiftlint:disable:this type_body_length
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

    @Test("multicam creates, switches and unlinks camera tracks")
    func multicamLifecycle() async throws { // swiftlint:disable:this function_body_length
        let model = TimelineDemoModel()
        let assetID = try #require(model.videoClips.first?.assetID)
        model.assetURLs[assetID] = URL(fileURLWithPath: "/tmp/multicam-fixture.mov")
        model.assetKinds[assetID] = .video
        model.assetDurations[assetID] = try #require(
            EditTime.time(seconds: 5, denominator: 1000)
        )
        let created = try await call(
            model,
            "manage_multicam",
            [
                "expected_timeline_version": model.bridgeTimelineVersion,
                "action": "create",
                "start_seconds": 0.0,
                "angles": [
                    ["asset_id": assetID.description, "duration_seconds": 1.0],
                    ["asset_id": assetID.description, "duration_seconds": 1.0]
                ]
            ]
        )
        #expect(created.isError == false, "\(created.text ?? "nil")")
        let payload = try #require(created.text?.data(using: .utf8))
        let createdJSON = try #require(
            JSONSerialization.jsonObject(with: payload) as? [String: Any]
        )
        let groupID = try #require(createdJSON["group_id"] as? String)
        let cams = try #require(createdJSON["cams"] as? [[String: Any]])
        #expect(cams.count == 2)
        #expect(createdJSON["visible_count"] as? Int == 1)
        let originalActive = try #require(createdJSON["active_clip_id"] as? String)
        let otherClip = try #require(
            cams.compactMap { $0["clip_id"] as? String }
                .first { $0 != originalActive }
        )
        let listed = try await call(model, "get_multicam", [:])
        #expect(listed.text?.contains(groupID) == true)
        let changed = try await call(
            model,
            "change_cam",
            [
                "expected_timeline_version": model.bridgeTimelineVersion,
                "clip_id": otherClip
            ]
        )
        #expect(changed.isError == false)
        let changedData = try #require(changed.text?.data(using: .utf8))
        let changedJSON = try #require(
            JSONSerialization.jsonObject(with: changedData) as? [String: Any]
        )
        #expect(changedJSON["active_clip_id"] as? String == otherClip)
        #expect(changedJSON["visible_count"] as? Int == 1)
        let hidden = model.project.sequences
            .flatMap(\.tracks)
            .filter { $0.name.hasPrefix("机位") && $0.isHidden }
        #expect(hidden.count == 1)
        let undone = try await call(
            model,
            "undo_timeline",
            ["expected_timeline_version": model.bridgeTimelineVersion]
        )
        #expect(undone.isError == false)
        let afterUndo = try await call(model, "get_multicam", ["group_id": groupID])
        let undoData = try #require(afterUndo.text?.data(using: .utf8))
        let undoJSON = try #require(
            JSONSerialization.jsonObject(with: undoData) as? [String: Any]
        )
        #expect(undoJSON["active_clip_id"] as? String == originalActive)
        #expect(undoJSON["visible_count"] as? Int == 1)
        let unlinked = try await call(
            model,
            "manage_multicam",
            [
                "expected_timeline_version": model.bridgeTimelineVersion,
                "action": "unlink",
                "group_id": groupID
            ]
        )
        #expect(unlinked.isError == false)
        #expect(model.project.sequences.flatMap(\.tracks).filter(\.isHidden).isEmpty)
        let empty = try await call(model, "get_multicam", [:])
        #expect(empty.text?.contains(groupID) == false)
    }

    @Test("search_media validates its query before touching the sidecar")
    func searchMediaValidation() async throws {
        let model = TimelineDemoModel()
        let response = try await call(model, "search_media", ["query": "   "])
        #expect(response.isError == true)
        #expect(response.text?.contains("query") == true)
    }

    @Test("organize_media renames, moves and deletes project media safely")
    func organizeMedia() async throws {
        let model = TimelineDemoModel()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-org-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("shot.mov")
        try Data("fixture".utf8).write(to: source)
        let mediaID = AssetID()
        model.assetURLs[mediaID] = source
        model.assetKinds[mediaID] = .video
        model.projectURL = root.appendingPathComponent("project.mnle")
        let renamed = try await call(
            model,
            "organize_media",
            ["asset_id": mediaID.description, "action": "rename", "name": "A-roll"]
        )
        #expect(renamed.isError == false, "\(renamed.text ?? "")")
        let renamedURL = root.appendingPathComponent("A-roll.mov")
        #expect(FileManager.default.fileExists(atPath: renamedURL.path))
        #expect(model.assetURLs[mediaID] == renamedURL)
        let moved = try await call(
            model,
            "organize_media",
            ["asset_id": mediaID.description, "action": "move", "folder": "B-roll"]
        )
        #expect(moved.isError == false, "\(moved.text ?? "")")
        let movedURL = root.appendingPathComponent("B-roll/A-roll.mov")
        #expect(FileManager.default.fileExists(atPath: movedURL.path))
        let escape = try await call(
            model,
            "organize_media",
            ["asset_id": mediaID.description, "action": "move", "folder": "../outside"]
        )
        #expect(escape.isError == true)
        let deleted = try await call(
            model,
            "organize_media",
            ["asset_id": mediaID.description, "action": "delete"]
        )
        #expect(deleted.isError == false, "\(deleted.text ?? "")")
        #expect(!FileManager.default.fileExists(atPath: movedURL.path))
        #expect(model.assetURLs[mediaID] == nil)
    }

    @Test("project packages export media and reopen from the package")
    func projectPackageRoundTrip() async throws {
        let model = TimelineDemoModel()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-pkg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("clip.mov")
        try Data("fixture".utf8).write(to: source)
        let mediaID = AssetID()
        model.assetURLs[mediaID] = source
        model.assetKinds[mediaID] = .video
        model.projectURL = root.appendingPathComponent("project.mnle")
        let exported = try await call(
            model,
            "export_project_package",
            ["output_name": "demo"]
        )
        #expect(exported.isError == false, "\(exported.text ?? "")")
        let data = try #require(exported.text?.data(using: .utf8))
        let json = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let packagePath = try #require(json["package_path"] as? String)
        #expect(FileManager.default.fileExists(
            atPath: URL(fileURLWithPath: packagePath).appendingPathComponent("Media/clip.mov").path
        ))
        let before = model.project
        let imported = try await call(
            model,
            "import_project_package",
            ["package_path": packagePath]
        )
        #expect(imported.isError == false, "\(imported.text ?? "")")
        #expect(model.project == before)
        #expect(model.assetURLs[mediaID]?.lastPathComponent == "clip.mov")
        #expect(model.assetURLs[mediaID]?.path.contains("demo.mnlepackage") == true)
    }
}
