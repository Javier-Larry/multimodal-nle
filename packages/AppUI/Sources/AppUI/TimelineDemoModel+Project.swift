import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    public func refreshRecentProjects() {
        recentProjects = RecentProjectsStore.load()
    }

    public func newProject() {
        reset()
        projectURL = nil
        isBrowsingProjects = false
        succeed("已新建示例项目。")
    }

    public func browseProjects() {
        recentProjects = RecentProjectsStore.load()
        isBrowsingProjects = true
    }

    public func loadProject(from url: URL) {
        do {
            let loaded = try ProjectDocumentStore.load(from: url)
            install(loaded)
            projectURL = url
            recentProjects = RecentProjectsStore.remember(url)
            isBrowsingProjects = false
            if loaded.missingAssets.isEmpty {
                succeed("已打开 \(url.lastPathComponent)。")
            } else {
                fail("已打开工程，但有 \(loaded.missingAssets.count) 个素材缺失。")
            }
            rebuildPreview()
        } catch {
            fail("无法打开工程：\(error)")
            recentProjects = RecentProjectsStore.load()
        }
    }

    public func saveProject(to url: URL) {
        let document = ProjectDocument(
            project: project,
            assetURLs: assetURLs,
            durations: assetDurations
        )
        do {
            try ProjectDocumentStore.save(document, to: url)
            projectURL = url
            recentProjects = RecentProjectsStore.remember(url)
            succeed("已保存 \(url.lastPathComponent)。")
        } catch {
            fail("保存失败：\(error)")
        }
    }

    private func install(_ loaded: LoadedProjectDocument) {
        project = loaded.document.project
        assetURLs = loaded.assets
        assetDurations = [:]
        for asset in loaded.document.assets {
            assetDurations[asset.id] = asset.duration
        }

        if let sequence = project.sequences.first {
            sequenceID = sequence.id
            videoTrackID = sequence.tracks.first { $0.kind == .video }?.id ?? TrackID()
            audioTrackID = sequence.tracks.first { $0.kind == .audio }?.id ?? TrackID()
            trackHeights = Dictionary(
                uniqueKeysWithValues: sequence.tracks.map { ($0.id, 76) }
            )
            selectedTrackID = sequence.tracks.first?.id ?? videoTrackID
            selectedClipID = sequence.tracks.flatMap(\.clips).first?.id
        } else {
            sequenceID = SequenceID()
            videoTrackID = TrackID()
            audioTrackID = TrackID()
            trackHeights = [videoTrackID: 76, audioTrackID: 76]
            selectedTrackID = videoTrackID
            selectedClipID = nil
        }

        isImportedTimeline = !assetURLs.isEmpty
        undoStack.removeAll()
        redoStack.removeAll()
        syncHistoryAvailability()
        syncTimelineDuration()
        editTime = 0
        isPlaying = false
        playback.stop()
    }
}
