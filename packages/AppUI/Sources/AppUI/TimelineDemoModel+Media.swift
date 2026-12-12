import AVFoundation
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Imports a local video file and puts its first clip on V1.
    ///
    /// The first import replaces the synthetic sample so the preview never
    /// mixes placeholder assets with real files. Later imports append.
    public func importVideo(from url: URL) async {
        do {
            let duration = try await Self.duration(of: url)
            let assetID = AssetID()
            let clipID = ClipID()

            try applyImport(assetID: assetID, clipID: clipID, duration: duration)
            assetURLs[assetID] = url
            assetDurations[assetID] = duration
            selectedClipID = clipID
            if let track = tracks.first(where: { $0.clips.contains { $0.id == clipID } }) {
                selectedTrackID = track.id
                if trackHeights[track.id] == nil {
                    trackHeights[track.id] = 72
                }
            }
            clearHistory()
            syncTimelineDuration()
            editTime = 0
            succeed("已导入 \(url.lastPathComponent)（\(secondsText(duration))）。按预览里的播放键。")
            isPlaying = true
            rebuildPreview(autoplay: true)
        } catch ImportError.unreadableDuration {
            fail("无法读取这个视频的时长。")
        } catch let error as TimelineEditError {
            fail(message(for: error))
        } catch {
            fail("导入失败：\(error.localizedDescription)")
        }
    }

    private static func duration(of url: URL) async throws -> RationalTime {
        let asset = AVURLAsset(url: url)
        let durationTime = try await asset.load(.duration)
        let seconds = CMTimeGetSeconds(durationTime)
        guard seconds.isFinite, seconds > 0 else {
            throw ImportError.unreadableDuration
        }
        return try RationalTime(num: Int64((seconds * 600).rounded()), den: 600)
    }

    /// The first import replaces the synthetic sample so the preview never
    /// mixes placeholder assets with real files. Later imports append.
    func applyImport(
        assetID: AssetID,
        clipID: ClipID,
        duration: RationalTime
    ) throws {
        let sourceRange = try TimeRange(start: .zero, end: duration)

        if isImportedTimeline {
            let trackID = try importTrackID()
            let start = clips(in: trackID).last?.destRange.end ?? .zero
            project = try project.insertingClip(
                assetID: assetID,
                sourceRange: sourceRange,
                at: start,
                in: sequenceID,
                track: trackID,
                id: clipID,
                sourceKind: assetKinds[assetID] ?? .video
            )
            return
        }

        let clip = try Clip(
            id: clipID,
            assetID: assetID,
            sourceKind: assetKinds[assetID] ?? .video,
            sourceRange: sourceRange,
            destRange: try TimeRange(start: .zero, end: duration)
        )
        let track = try Track(id: videoTrackID, kind: .video, clips: [clip])
        let sequence = try Sequence(
            id: sequenceID,
            name: "Imported Sequence",
            tracks: [track]
        )
        project = try Project(
            schemaVersion: project.schemaVersion,
            frameRate: project.frameRate,
            sequences: [sequence]
        )
        isImportedTimeline = true
    }

    /// Later imports append to the selected video track; when every track was
    /// removed, a fresh video track is created first.
    private func importTrackID() throws -> TrackID {
        if let target = targetVideoTrackID {
            return target
        }
        let before = Set(tracks.map(\.id))
        project = try project.addingTrack(kind: .video, in: sequenceID)
        guard let newTrack = tracks.first(where: { !before.contains($0.id) }) else {
            throw ImportError.trackUnavailable
        }
        trackHeights[newTrack.id] = 72
        selectedTrackID = newTrack.id
        return newTrack.id
    }

    var currentSequence: Sequence? {
        project.sequences.first { $0.id == sequenceID }
    }

    /// Rebuilds the preview after an edit. Older builds are dropped by the
    /// playback controller's generation counter.
    func rebuildPreview(autoplay: Bool = false) {
        guard isImportedTimeline, let sequence = currentSequence else { return }
        let plan: CompositionPlan
        do {
            plan = try CompositionPlan.make(sequence: sequence, in: project)
        } catch {
            previewMessage = previewDescription(error)
            return
        }
        let hasAudio = plan.allAudioTracks.contains { !$0.isEmpty }
        guard !plan.videoSegments.isEmpty || hasAudio else {
            playback.stop()
            return
        }

        let assets = assetURLs
        let seek = (try? RationalTime(num: Int64((editTime * 2).rounded()), den: 2)) ?? .zero
        if !autoplay {
            isPlaying = false
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await playback.load(
                    plan: plan,
                    assets: assets,
                    seekTo: seek,
                    autoplay: autoplay
                )
                previewMessage = nil
            } catch {
                isPlaying = false
                previewMessage = previewDescription(error)
            }
        }
    }

    func seekPreview() {
        guard isImportedTimeline else { return }
        let seek = (try? RationalTime(num: Int64((editTime * 2).rounded()), den: 2)) ?? .zero
        playback.seek(to: seek)
    }

    /// Keep the visible timeline long enough for the content plus its tail.
    func syncTimelineDuration() {
        let end = allClips.map(\.destRange.end).max() ?? .zero
        let seconds = Double(end.num) / Double(end.den)
        // Still/text clips can be extended; keep a longer working canvas so the
        // trim handles can reach beyond the initial three seconds.
        let hasStill = allClips.contains { $0.sourceKind != .video }
        let base = hasStill ? max(60, timelineDuration) : 24
        timelineDuration = max(base, seconds + 2)
        if editTime > maxEditTime {
            editTime = maxEditTime
        }
    }

    /// Play/pause without giving the UI ownership of the AVPlayer. When there
    /// is no item yet, an imported timeline rebuilds and starts playback.
    public func togglePlayback() {
        if isPlaying {
            playback.player.pause()
            isPlaying = false
            return
        }
        guard isImportedTimeline else {
            fail("先导入视频，再播放预览。")
            return
        }
        if playback.player.currentItem == nil {
            rebuildPreview(autoplay: true)
        } else {
            playback.player.play()
        }
        isPlaying = true
    }

    private func previewDescription(_ error: any Error) -> String {
        guard let pipelineError = error as? RenderPipelineError else {
            return "预览不可用：\(error.localizedDescription)"
        }
        switch pipelineError {
        case .emptyTimeline:
            return "时间轴还没有可播放的片段。"
        case .assetMissing:
            return "找不到素材文件，请重新导入。"
        case .noVideoTrack:
            return "这个素材没有视频轨。"
        case .compositionTrackUnavailable:
            return "无法创建播放轨道。"
        case .invalidRenderSettings:
            return "预览分辨率或帧率无效。"
        case let .lutInvalid(path, reason):
            return "LUT \(URL(fileURLWithPath: path).lastPathComponent) 不可用：\(reason)"
        case let .imageInvalid(assetID):
            return "图片素材不可用：\(assetID)"
        case .missingNestedSequence, .nestedSequenceCycle, .nestedSequenceTooDeep:
            return nestedDescription(pipelineError)
        }
    }

    private func nestedDescription(_ error: RenderPipelineError) -> String {
        switch error {
        case .missingNestedSequence:
            "嵌套序列不存在，可能已被删除。"
        case .nestedSequenceCycle:
            "序列嵌套形成循环。"
        case .nestedSequenceTooDeep:
            "嵌套层级超过 \(Project.maxNestingDepth) 层，请先展平。"
        default:
            "嵌套序列不可用。"
        }
    }
}

extension TimelineDemoModel {
    /// Adds an already-imported asset to the timeline. The first add replaces
    /// the synthetic sample, later adds append to the selected video track.
    public func appendAssetToTimeline(_ assetID: AssetID) {
        guard let duration = assetDurations[assetID] else {
            fail("这个素材还没有可用的时长。")
            return
        }
        let clipID = ClipID()
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            try applyImport(assetID: assetID, clipID: clipID, duration: duration)
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            if let track = tracks.first(where: { $0.clips.contains { $0.id == clipID } }) {
                selectedTrackID = track.id
                if trackHeights[track.id] == nil {
                    trackHeights[track.id] = 76
                }
            }
            selectedClipID = clipID
            syncTimelineDuration()
            succeed("已把素材加到时间轴。")
            rebuildPreview()
        } catch let error as TimelineEditError {
            fail(message(for: error))
        } catch {
            fail("添加素材失败：\(error)")
        }
    }
}

private enum ImportError: Error {
    case unreadableDuration
    case trackUnavailable

}
