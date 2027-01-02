import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    public var hasRecovery: Bool {
        autosaveStore.exists
    }

    /// Autosave runs on the UI run loop so tests that only touch the model do
    /// not write to Application Support.
    public func startAutosave(interval: TimeInterval = 5) {
        persistBridgeEdits = true
        guard autosaveTimer == nil else { return }
        let timer = Timer.scheduledTimer(
            withTimeInterval: interval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.autosaveIfNeeded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autosaveTimer = timer
    }

    public func stopAutosave() {
        autosaveTimer?.invalidate()
        autosaveTimer = nil
    }

    func autosaveIfNeeded() {
        guard project != lastAutosavedProject
            || assetURLs != lastAutosavedAssetURLs
        else {
            return
        }
        let document = ProjectDocument(
            project: project,
            assetURLs: assetURLs,
            durations: assetDurations,
            renderWidth: renderWidth,
            renderHeight: renderHeight
        )
        do {
            try autosaveStore.save(document)
            lastAutosavedProject = project
            lastAutosavedAssetURLs = assetURLs
            autosavedAt = .now
        } catch {
            // Autosave is best effort; a failed recovery copy must not block
            // the edit the user is making.
        }
    }

    /// Called after a successful explicit save: the user file is now the
    /// source of truth, so the recovery copy is redundant.
    func didSaveProjectExplicitly() {
        autosaveStore.clear()
        lastAutosavedProject = project
        lastAutosavedAssetURLs = assetURLs
        autosavedAt = nil
    }

    public func recoverAutosave() {
        do {
            guard let loaded = try autosaveStore.load() else {
                fail("没有可恢复的自动保存。")
                return
            }
            install(loaded)
            projectURL = nil
            isBrowsingProjects = false
            autosavedAt = loaded.document.modifiedAt
            succeed("已恢复自动保存；记得另存为工程。")
        } catch {
            fail("恢复自动保存失败：\(error)")
        }
    }
}
