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
            durations: assetDurations,
            renderWidth: renderWidth,
            renderHeight: renderHeight
        )
        do {
            try ProjectDocumentStore.save(document, to: url)
            projectURL = url
            recentProjects = RecentProjectsStore.remember(url)
            didSaveProjectExplicitly()
            succeed("已保存 \(url.lastPathComponent)。")
        } catch {
            fail("保存失败：\(error)")
        }
    }

    func install(_ loaded: LoadedProjectDocument) {
        project = loaded.document.project
        renderWidth = loaded.document.renderWidth
        renderHeight = loaded.document.renderHeight
        assetURLs = loaded.assets
        assetDurations = [:]
        assetKinds = [:]
        for asset in loaded.document.assets {
            assetDurations[asset.id] = asset.duration
            if let url = loaded.assets[asset.id],
               StillAssetSupport.isImage(url) {
                assetKinds[asset.id] = .image
            } else {
                assetKinds[asset.id] = .video
            }
        }

        sequenceStack.removeAll()
        let rootID = project.rootSequenceID ?? project.sequences.first?.id
        if let sequence = project.sequences.first(where: { $0.id == rootID }) {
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

        let hasNonVideoClip = project.sequences
            .flatMap(\.tracks)
            .flatMap(\.clips)
            .contains { $0.sourceKind != .video }
        isImportedTimeline = !assetURLs.isEmpty || hasNonVideoClip
        missingAssetRefs = loaded.document.assets.filter {
            loaded.missingAssets.contains($0.id)
        }
        undoStack.removeAll()
        redoStack.removeAll()
        syncHistoryAvailability()
        syncTimelineDuration()
        editTime = 0
        isPlaying = false
        playback.stop()
    }

    public var projectSummary: String {
        let fps = Double(project.frameRate.num) / Double(project.frameRate.den)
        return String(
            format: "%d 视频轨 · %d 音频轨 · %d 片段 · %.0f fps",
            videoTracks.count,
            audioTracks.count,
            allClips.count,
            fps
        )
    }
}
