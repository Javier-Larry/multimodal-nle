import AppKit
import TimelineCore

extension TimelineCanvasNSView {
    func handleTrackResize(at point: CGPoint, layout: CanvasLayout) -> Bool {
        guard let resize = trackResizeTarget(at: point, layout: layout) else {
            return false
        }
        dragSession = .trackResize(
            trackID: resize.trackID,
            startY: point.y,
            startHeight: resize.height
        )
        return true
    }

    func handleRulerClick(
        event: NSEvent,
        at point: CGPoint,
        layout: CanvasLayout
    ) -> Bool {
        guard point.y <= CanvasLayout.rulerHeight else { return false }

        if event.modifierFlags.contains(.option) {
            onAddMarker?(layout.snappedSeconds(atX: point.x))
            return true
        }
        if let markerTime = markerTime(at: point, layout: layout) {
            editTime = markerTime
            onEditTimeChange?(markerTime)
            return true
        }

        dragSession = .editLine
        updateEditTime(at: point, layout: layout)
        return true
    }

    func handleTrackHeader(at point: CGPoint, layout: CanvasLayout) -> Bool {
        guard point.x < CanvasLayout.headerWidth else { return false }
        for (index, track) in tracks.enumerated() {
            let row = layout.rowRect(index)
            guard row.minY <= point.y, point.y < row.maxY else { continue }
            onSelectTrack?(track.id)
            return true
        }
        return false
    }

    func handleEditLine(at point: CGPoint, layout: CanvasLayout) -> Bool {
        let lineX = layout.x(for: editTime)
        guard abs(point.x - lineX) <= 6, point.y <= layout.lastRowMaxY else {
            return false
        }
        dragSession = .editLine
        updateEditTime(at: point, layout: layout)
        return true
    }

    func handleClipClick(
        _ hit: ClipHit,
        event: NSEvent,
        at point: CGPoint,
        layout: CanvasLayout
    ) {
        onSelectTrack?(hit.trackID)
        onSelect?(hit.clip.id)

        if tool == .razor {
            onSplit?(hit.clip.id, layout.snappedSeconds(atX: point.x))
            return
        }

        guard event.modifierFlags.contains(.option) else { return }
        let isSlip = event.modifierFlags.contains(.shift)
        dragSession = isSlip
            ? .slip(clipID: hit.clip.id, startX: point.x)
            : .slide(clipID: hit.clip.id, startX: point.x)
        dragPreview = CanvasDragPreview(
            clipID: hit.clip.id,
            deltaSeconds: 0,
            isSlip: isSlip
        )
        needsDisplay = true
    }

    func updateEditTime(at point: CGPoint, layout: CanvasLayout) {
        let snapped = layout.snappedSeconds(
            atX: point.x,
            edges: snapEdges,
            playhead: nil,
            snap: snappingEnabled
        )
        let upperBound = max(duration - 2, 0)
        let clamped = min(max(snapped, 0), upperBound)
        editTime = clamped
        needsDisplay = true
        onEditTimeChange?(clamped)
    }

    var snapEdges: [Double] {
        tracks.flatMap(\.clips).flatMap { clip in
            [
                Double(clip.destRange.start.num) / Double(clip.destRange.start.den),
                Double(clip.destRange.end.num) / Double(clip.destRange.end.den)
            ]
        }
    }

    /// Header buttons are checked before plain header selection so a click on
    /// M/L/H does not also change the selected track.
    func handleHeaderButtons(at point: CGPoint, layout: CanvasLayout) -> Bool {
        guard point.x < CanvasLayout.headerWidth else { return false }
        for (index, track) in tracks.enumerated() {
            let buttons = layout.headerButtons(index: index)
            if buttons.mute.contains(point) {
                onToggleMute?(track.id)
                return true
            }
            if buttons.lock.contains(point) {
                onToggleLock?(track.id)
                return true
            }
            if buttons.hide.contains(point) {
                onToggleHidden?(track.id)
                return true
            }
        }
        return false
    }

    func preview(
        for session: DragSession,
        at point: CGPoint,
        layout: CanvasLayout
    ) -> CanvasDragPreview? {
        switch session {
        case let .slide(clipID, startX):
            let delta = layout.seconds(atX: point.x) - layout.seconds(atX: startX)
            return CanvasDragPreview(
                clipID: clipID,
                deltaSeconds: (delta * 2).rounded() / 2,
                isSlip: false
            )
        case let .slip(clipID, startX):
            let delta = layout.seconds(atX: point.x) - layout.seconds(atX: startX)
            return CanvasDragPreview(
                clipID: clipID,
                deltaSeconds: (delta * 2).rounded() / 2,
                isSlip: true
            )
        default:
            return nil
        }
    }

    func markerTime(at point: CGPoint, layout: CanvasLayout) -> Double? {
        let inMarkerBand = point.y >= CanvasLayout.rulerHeight - 16
            && point.y <= CanvasLayout.rulerHeight
        for marker in markers {
            let markerX = layout.x(for: marker.time)
            if abs(point.x - markerX) <= 6, inMarkerBand {
                return layout.seconds(of: marker.time)
            }
        }
        return nil
    }

    func trackResizeTarget(
        at point: CGPoint,
        layout: CanvasLayout
    ) -> (trackID: TrackID, height: CGFloat)? {
        for (index, track) in tracks.enumerated() {
            let row = layout.rowRect(index)
            if point.y >= row.maxY - 4, point.y <= row.maxY + 3 {
                return (track.id, trackHeights[index])
            }
        }
        return nil
    }

    func clipHit(at point: CGPoint, layout: CanvasLayout) -> ClipHit? {
        for (index, track) in tracks.enumerated() {
            let rowRect = layout.rowRect(index)
            guard rowRect.contains(point) else { continue }
            for clip in track.clips {
                let startX = layout.x(for: clip.destRange.start)
                let endX = layout.x(for: clip.destRange.end)
                let rect = CGRect(
                    x: startX,
                    y: rowRect.minY,
                    width: max(endX - startX, 1),
                    height: rowRect.height
                )
                if rect.contains(point) {
                    return ClipHit(clip: clip, trackID: track.id)
                }
            }
        }
        return nil
    }

    /// Selected clip edges act as trim handles. Hovering is not tracked by
    /// NSView, so the handle is always available on the selected clip.
    func handleTrimStart(at point: CGPoint, layout: CanvasLayout) -> Bool {
        guard
            let selectedClipID,
            let index = tracks.firstIndex(where: {
                $0.clips.contains { $0.id == selectedClipID }
            }),
            let clip = tracks[index].clips.first(where: { $0.id == selectedClipID })
        else {
            return false
        }
        let row = layout.rowRect(index)
        guard row.contains(point) else { return false }
        let startX = layout.x(for: clip.destRange.start)
        let endX = layout.x(for: clip.destRange.end)
        if abs(point.x - startX) <= 7 {
            dragSession = .trim(clipID: selectedClipID, edge: .leading)
            trimPreview = CanvasTrimPreview(
                clipID: selectedClipID,
                edge: .leading,
                seconds: layout.seconds(of: clip.destRange.start)
            )
            needsDisplay = true
            return true
        }
        if abs(point.x - endX) <= 7 {
            dragSession = .trim(clipID: selectedClipID, edge: .trailing)
            trimPreview = CanvasTrimPreview(
                clipID: selectedClipID,
                edge: .trailing,
                seconds: layout.seconds(of: clip.destRange.end)
            )
            needsDisplay = true
            return true
        }
        return false
    }
}
