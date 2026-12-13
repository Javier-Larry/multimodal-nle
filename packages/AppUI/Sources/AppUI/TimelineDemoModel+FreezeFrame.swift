import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Samples the current frame, writes it as a PNG, and inserts a 2-second
    /// still at the playhead. The result is an ordinary image clip, so it can
    /// be trimmed, extended, graded, or deleted.
    public func freezeFrameAtPlayhead(durationSeconds: Double = 2) async {
        guard let sequence = currentSequence,
              !assetURLs.isEmpty,
              let track = selectedTrack,
              track.kind == .video,
              !track.isLocked else {
            fail("先导入素材并选一条视频轨，再冻结帧。")
            return
        }
        do {
            let plan = try compositionPlan()
            let settings = try RenderSettings(
                width: 1920,
                height: 1080,
                frameRate: project.frameRate
            )
            let time = (try? RationalTime(
                num: Int64((editTime * 600).rounded()),
                den: 600
            )) ?? .zero
            let buffer = try await FrameSampler().bgraFrame(
                plan: plan,
                assets: assetURLs,
                settings: settings,
                at: time
            )
            let directory = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("MultimodalNLE/Freeze")
            let url = directory.appendingPathComponent(
                "freeze-\(UUID().uuidString).png"
            )
            try FreezeFrameWriter.writePNG(buffer, to: url)
            try insertFreezeFrame(
                url: url,
                at: (try? RationalTime(
                    num: Int64((editTime * 600).rounded()),
                    den: 600
                )) ?? .zero,
                trackID: track.id,
                sequenceID: sequence.id,
                seconds: durationSeconds
            )
        } catch {
            fail("冻结帧失败：\(error.localizedDescription)")
        }
    }

    private func insertFreezeFrame(
        url: URL,
        at time: RationalTime,
        trackID: TrackID,
        sequenceID: SequenceID,
        seconds: Double
    ) throws {
        let clamped = min(max(seconds, 0.5), 60)
        let duration = try RationalTime(
            num: Int64((clamped * 1000).rounded()),
            den: 1000
        )
        let range = try TimeRange(start: .zero, end: duration)
        let assetID = AssetID()
        let clipID = ClipID()
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        assetURLs[assetID] = url
        assetDurations[assetID] = duration
        assetKinds[assetID] = .image
        project = try project.insertingClip(
            assetID: assetID,
            sourceRange: range,
            at: time,
            in: sequenceID,
            track: trackID,
            id: clipID,
            sourceKind: .image
        )
        undoStack.append(snapshot)
        redoStack.removeAll()
        syncHistoryAvailability()
        selectedClipID = clipID
        selectedTrackID = trackID
        syncTimelineDuration()
        rebuildPreview()
        succeed("已在播放头插入 \(String(format: "%.1f", clamped)) 秒冻结帧。")
    }
}
