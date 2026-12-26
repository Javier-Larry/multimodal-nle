import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Re-encodes the selected clip backwards (audio omitted) and swaps the
    /// timeline clip to the new file. Timing and effects stay in place.
    public func reverseSelectedClip() async {
        guard !isTimeEffectProcessing else { return }
        guard let clip = selectedClip,
              clip.sourceKind == .video,
              let track = tracks.first(where: {
                  $0.clips.contains { $0.id == clip.id }
              }),
              !track.isLocked,
              let url = assetURLs[clip.assetID] else {
            fail("先选一个视频片段，再倒放。")
            return
        }
        isTimeEffectProcessing = true
        defer { isTimeEffectProcessing = false }
        succeed("正在倒放，短视频需要几秒…")
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MultimodalNLE/Reverse")
        let output = directory.appendingPathComponent(
            "reverse-\(UUID().uuidString).mp4"
        )
        do {
            try await ReverseMovieWriter.writeReversed(
                source: url,
                sourceRange: clip.sourceRange,
                frameRate: project.frameRate,
                output: output
            )
            let duration = clip.destRange.duration
            let assetID = AssetID()
            assetURLs[assetID] = output
            assetDurations[assetID] = duration
            assetKinds[assetID] = .video
            try replaceWithReverse(
                clip,
                track: track,
                assetID: assetID,
                duration: duration
            )
        } catch {
            fail("倒放失败：\(error.localizedDescription)")
        }
    }

    private func replaceWithReverse(
        _ clip: Clip,
        track: Track,
        assetID: AssetID,
        duration: RationalTime
    ) throws {
        let replacement = try reversedClip(
            clip,
            assetID: assetID,
            duration: duration
        )
        guard let sequence = currentSequence else {
            fail("当前序列不存在。")
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        project = try replacing(
            track: track,
            clip: clip,
            with: replacement,
            sequence: sequence
        )
        undoStack.append(snapshot)
        redoStack.removeAll()
        syncHistoryAvailability()
        selectedClipID = clip.id
        selectedTrackID = track.id
        syncTimelineDuration()
        rebuildPreview()
        succeed("已倒放这一段（含倒放音频）。")
    }

    private func reversedClip(
        _ clip: Clip,
        assetID: AssetID,
        duration: RationalTime
    ) throws -> Clip {
        try Clip(
            id: clip.id,
            assetID: assetID,
            sourceRange: try TimeRange(start: .zero, end: duration),
            destRange: clip.destRange,
            audioMode: .embedded,
            transform: clip.transform,
            blendMode: clip.blendMode,
            transitionOut: clip.transitionOut,
            animation: clip.animation,
            color: clip.color,
            lut: clip.lut,
            chromaKey: clip.chromaKey,
            secondaryGrade: clip.secondaryGrade,
            masks: clip.masks
        )
    }

    private func replacing(
        track: Track,
        clip: Clip,
        with replacement: Clip,
        sequence: Sequence
    ) throws -> Project {
        let newTrack = try Track(
            id: track.id,
            kind: track.kind,
            name: track.name,
            isMuted: track.isMuted,
            isHidden: track.isHidden,
            isLocked: track.isLocked,
            clips: track.clips.map { $0.id == clip.id ? replacement : $0 }
        )
        let newSequence = try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: sequence.tracks.map {
                $0.id == track.id ? newTrack : $0
            },
            markers: sequence.markers
        )
        return try Project(
            frameRate: project.frameRate,
            sequences: project.sequences.map {
                $0.id == sequence.id ? newSequence : $0
            }
        )
    }
}
