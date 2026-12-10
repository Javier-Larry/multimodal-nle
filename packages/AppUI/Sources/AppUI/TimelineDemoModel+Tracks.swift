import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Insert/overwrite/ripple target the selected video track. When an audio
    /// track is selected they fall back to the first video track.
    public var targetVideoTrackID: TrackID? {
        if let selectedTrack, selectedTrack.kind == .video {
            return selectedTrack.id
        }
        return videoTracks.first?.id
    }

    public func selectTrack(_ id: TrackID) {
        guard tracks.contains(where: { $0.id == id }) else { return }
        selectedTrackID = id
    }

    public func trackHeight(for trackID: TrackID) -> CGFloat {
        trackHeights[trackID] ?? 72
    }

    /// Track height is a view preference, so it is deliberately excluded from
    /// undo snapshots and project JSON.
    public func setTrackHeight(_ height: CGFloat, for trackID: TrackID) {
        guard tracks.contains(where: { $0.id == trackID }) else { return }
        trackHeights[trackID] = min(max(height, 44), 140)
    }

    public func addTrack(_ kind: TrackKind) {
        let previousIDs = Set(tracks.map(\.id))
        let title = kind == .video ? "视频轨" : "音频轨"
        let added = commit(
            { try $0.addingTrack(kind: kind, in: self.sequenceID) },
            success: "已添加\(title)。"
        )
        guard added, let newTrack = tracks.first(where: { !previousIDs.contains($0.id) }) else {
            return
        }
        trackHeights[newTrack.id] = 72
        selectedTrackID = newTrack.id
    }

    public func removeSelectedTrack() {
        guard let track = selectedTrack else {
            fail("没有可删除的轨道。")
            return
        }
        let removedID = track.id
        let removed = commit(
            { try $0.removingTrack(removedID, in: self.sequenceID) },
            success: "已删除轨道。"
        )
        guard removed else { return }
        trackHeights.removeValue(forKey: removedID)
        selectedTrackID = tracks.first?.id ?? videoTrackID
        if let selectedClipID, !containsClip(selectedClipID) {
            self.selectedClipID = allClips.first?.id
        }
    }

    public func toggleTrackMuted() {
        guard let track = selectedTrack else { return }
        _ = commit(
            {
                try $0.updatingTrack(
                    track.id,
                    in: self.sequenceID,
                    isMuted: !track.isMuted
                )
            },
            success: track.isMuted ? "已取消静音。" : "已静音当前轨道。"
        )
    }

    public func toggleTrackHidden() {
        guard let track = selectedTrack else { return }
        _ = commit(
            {
                try $0.updatingTrack(
                    track.id,
                    in: self.sequenceID,
                    isHidden: !track.isHidden
                )
            },
            success: track.isHidden ? "已显示当前轨道。" : "已隐藏当前轨道。"
        )
    }

    public func toggleTrackLocked() {
        guard let track = selectedTrack else { return }
        _ = commit(
            {
                try $0.updatingTrack(
                    track.id,
                    in: self.sequenceID,
                    isLocked: !track.isLocked
                )
            },
            success: track.isLocked ? "已解锁当前轨道。" : "已锁定当前轨道。"
        )
    }

    public func toggleTrackMuted(_ trackID: TrackID) {
        guard let track = tracks.first(where: { $0.id == trackID }) else { return }
        _ = commit(
            {
                try $0.updatingTrack(
                    trackID,
                    in: self.sequenceID,
                    isMuted: !track.isMuted
                )
            },
            success: track.isMuted ? "已取消静音。" : "已静音轨道。"
        )
    }

    public func toggleTrackHidden(_ trackID: TrackID) {
        guard let track = tracks.first(where: { $0.id == trackID }) else { return }
        _ = commit(
            {
                try $0.updatingTrack(
                    trackID,
                    in: self.sequenceID,
                    isHidden: !track.isHidden
                )
            },
            success: track.isHidden ? "已显示轨道。" : "已隐藏轨道。"
        )
    }

    public func toggleTrackLocked(_ trackID: TrackID) {
        guard let track = tracks.first(where: { $0.id == trackID }) else { return }
        _ = commit(
            {
                try $0.updatingTrack(
                    trackID,
                    in: self.sequenceID,
                    isLocked: !track.isLocked
                )
            },
            success: track.isLocked ? "已解锁轨道。" : "已锁定轨道。"
        )
    }
}
