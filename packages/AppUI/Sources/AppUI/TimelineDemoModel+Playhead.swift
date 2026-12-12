import AVFoundation
import Foundation

extension TimelineDemoModel {
    func startPlayheadSync() {
        stopPlayheadSync()
        let timer = Timer.scheduledTimer(
            withTimeInterval: 1.0 / 30.0,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncPlayhead()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        playheadTimer = timer
    }

    func stopPlayheadSync() {
        playheadTimer?.invalidate()
        playheadTimer = nil
    }

    /// Keeps `editTime` and the timeline scroll attached to the AVPlayer while
    /// playback is running. Without this the canvas freezes at the old seek
    /// position even though the preview keeps playing.
    func syncPlayhead() {
        guard isPlaying, playback.player.currentItem != nil else {
            return
        }
        let seconds = CMTimeGetSeconds(playback.player.currentTime())
        guard seconds.isFinite else { return }
        let clamped = min(max(seconds, 0), maxEditTime)
        editTime = clamped
        followPlayhead(clamped)

        if playback.player.timeControlStatus == .paused, clamped > 0.05 {
            isPlaying = false
        }
    }

    private func followPlayhead(_ seconds: Double) {
        let visible = max(timelineVisibleSeconds, 2)
        let leftEdge = timelineScroll + visible * 0.1
        let rightEdge = timelineScroll + visible * 0.85
        if seconds < leftEdge || seconds > rightEdge {
            timelineScroll = max(seconds - visible * 0.25, 0)
        }
    }

    /// Canvas drags report screen positions; clamp before they reach the
    /// timeline so a stray drag cannot leave the demo timeline.
    public func setEditTime(_ seconds: Double) {
        editTime = min(max(seconds, 0), maxEditTime)
        if isImportedTimeline {
            seekPreview()
        }
    }
}
