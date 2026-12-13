import Foundation
import RenderPipeline
import Testing
import TimelineCore
@testable import AppUI

@Suite("Autosave")
@MainActor
struct AutosaveTests {
    @Test("autosave writes a recovery document that can be restored")
    func roundTrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("autosave-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AutosaveStore(directory: directory)
        let document = ProjectDocument(
            project: try Project(
                frameRate: RationalTime(num: 30, den: 1),
                sequences: [
                    try Sequence(name: "恢复测试", tracks: [])
                ]
            ),
            assetURLs: [:]
        )
        try store.save(document)
        #expect(store.exists)
        let loaded = try #require(try store.load())
        #expect(loaded.document.project.sequences.count == 1)
        #expect(loaded.document.project.sequences[0].name == "恢复测试")
        store.clear()
        #expect(!store.exists)
    }

    @Test("model autosave captures edits and recovers them")
    func modelRecovery() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("autosave-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = TimelineDemoModel()
        model.autosaveStore = AutosaveStore(directory: directory)
        let before = model.project.sequences.count
        model.createSequence(name: "自动保存序列")
        #expect(model.project.sequences.count == before + 1)
        model.autosaveIfNeeded()
        #expect(model.autosaveStore.exists)
        #expect(model.autosavedAt != nil)

        let recovered = TimelineDemoModel()
        recovered.autosaveStore = AutosaveStore(directory: directory)
        #expect(recovered.hasRecovery)
        recovered.recoverAutosave()
        #expect(recovered.project.sequences.count == before + 1)
        #expect(
            recovered.project.sequences.contains { $0.name == "自动保存序列" }
        )
    }
}
