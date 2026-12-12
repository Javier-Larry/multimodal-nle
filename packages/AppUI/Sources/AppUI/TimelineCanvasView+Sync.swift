import AppKit
import TimelineCore

extension TimelineCanvasNSView {
    func sync(with model: TimelineDemoModel) {
        tracks = model.tracks
        selectedTrackID = model.selectedTrackID
        selectedClipID = model.selectedClipID
        editTime = model.editTime
        duration = model.timelineDuration
        trackHeightsByID = model.trackHeights
        markers = model.markers
        pixelsPerSecond = model.timelineZoom
        scrollSeconds = model.timelineScroll
        frameRate = Double(model.project.frameRate.num) / Double(model.project.frameRate.den)
        assetURLs = model.assetURLs
        snappingEnabled = model.snappingEnabled
        model.timelineVisibleSeconds = max(
            Double(bounds.width - CanvasLayout.headerWidth - CanvasLayout.rightPadding)
                / max(pixelsPerSecond, 1),
            1
        )
        MediaPreviewCache.shared.onChange = { [weak self] in
            self?.needsDisplay = true
        }

        let toolChanged = tool != model.tool
        tool = model.tool
        if toolChanged {
            window?.invalidateCursorRects(for: self)
        }

        onSelect = { [weak model] id in model?.selectClip(id) }
        onSelectTrack = { [weak model] id in model?.selectTrack(id) }
        onEditTimeChange = { [weak model] time in model?.setEditTime(time) }
        onSplit = { [weak model] id, seconds in model?.splitClip(id, at: seconds) }
        onSlide = { [weak model] seconds in model?.slideSelectedClip(by: seconds) }
        onSlip = { [weak model] seconds in model?.slipSelectedClip(by: seconds) }
        onTrackHeightChange = { [weak model] id, height in
            model?.setTrackHeight(height, for: id)
        }
        onAddMarker = { [weak model] seconds in model?.addMarker(at: seconds) }
        onToggleMute = { [weak model] id in model?.toggleTrackMuted(id) }
        onToggleLock = { [weak model] id in model?.toggleTrackLocked(id) }
        onToggleHidden = { [weak model] id in model?.toggleTrackHidden(id) }
        onZoomChange = { [weak model] value in model?.timelineZoom = value }
        onScrollChange = { [weak model] value in model?.timelineScroll = value }
        onTrim = { [weak model] _, edge, seconds in
            model?.trimSelectedClip(edge: edge, to: seconds)
        }
        onDropAsset = { [weak model] assetID, seconds, trackID in
            model?.insertAsset(assetID, at: seconds, trackID: trackID)
        }
        self.model = model
    }

    var trackHeights: [CGFloat] {
        tracks.map { trackHeightsByID[$0.id] ?? 76 }
    }

    func makeLayout() -> CanvasLayout {
        CanvasLayout(
            bounds: bounds,
            duration: duration,
            trackHeights: trackHeights,
            pixelsPerSecond: pixelsPerSecond,
            scrollSeconds: scrollSeconds,
            frameDuration: 1 / max(frameRate, 1)
        )
    }
}
