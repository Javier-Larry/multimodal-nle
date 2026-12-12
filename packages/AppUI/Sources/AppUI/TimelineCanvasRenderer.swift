import AppKit
import TimelineCore

/// A transient drag preview owned by the canvas, never by the model.
struct CanvasDragPreview: Equatable {
    let clipID: ClipID
    let deltaSeconds: Double
    let isSlip: Bool
}

/// Draws the ruler, track headers, clips, markers, and playhead.
@MainActor
struct TimelineCanvasRenderer {
    let bounds: CGRect
    let duration: Double
    let tracks: [Track]
    let selectedTrackID: TrackID?
    let selectedClipID: ClipID?
    let editTime: Double
    var trackHeights: [CGFloat] = [76, 76]
    var markers: [Marker] = []
    var tool: TimelineDemoModel.CanvasTool = .select
    var dragPreview: CanvasDragPreview?
    var trimPreview: CanvasTrimPreview?
    var dropTarget: CanvasDropTarget?
    var pixelsPerSecond: Double = 18
    var scrollSeconds: Double = 0
    var frameRate: Double = 30
    var assetURLs: [AssetID: URL] = [:]
    var sequenceNames: [SequenceID: String] = [:]

    func draw() {
        let layout = CanvasLayout(
            bounds: bounds,
            duration: duration,
            trackHeights: trackHeights,
            pixelsPerSecond: pixelsPerSecond,
            scrollSeconds: scrollSeconds,
            frameDuration: 1 / max(frameRate, 1)
        )
        drawRuler(layout)
        drawRows(layout)
        drawMarkers(layout)
        drawDragPreview(layout)
        drawTrimPreview(layout)
        drawDropTarget(layout)
        drawEmptyHint(layout)
        drawEditLine(layout)
    }

    // MARK: - Ruler

    private func drawRuler(_ layout: CanvasLayout) {
        Palette.panel.setFill()
        CGRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: CanvasLayout.rulerHeight
        ).fill()

        let attributes = CanvasText.attributes(
            size: 9,
            weight: .medium,
            color: Palette.dimText
        )
        let step = Self.rulerStep(pixelsPerSecond: layout.pixelsPerSecond)
        var second = (layout.scrollSeconds / step).rounded(.down) * step
        while second <= layout.scrollSeconds + layout.visibleSeconds + step {
            let tickX = layout.x(for: second)
            if tickX >= layout.timelineMinX, tickX <= layout.timelineMaxX {
                Palette.tick.setFill()
                CGRect(
                    x: tickX - 0.5,
                    y: CanvasLayout.rulerHeight - 9,
                    width: 1,
                    height: 9
                ).fill()
                let label = TimelineTimecode.string(
                    seconds: second,
                    frameRate: frameRate
                ) as NSString
                label.draw(
                    at: CGPoint(x: tickX + 4, y: 8),
                    withAttributes: attributes
                )
            }
            second += step
        }

        Palette.headerBackground.setFill()
        CGRect(
            x: 0,
            y: 0,
            width: CanvasLayout.headerWidth,
            height: CanvasLayout.rulerHeight
        ).fill()
        ("时间轴" as NSString).draw(
            at: CGPoint(x: 12, y: 10),
            withAttributes: CanvasText.attributes(
                size: 10,
                weight: .semibold,
                color: Palette.dimText
            )
        )
    }

    private static func rulerStep(pixelsPerSecond: Double) -> Double {
        let target = 88 / max(pixelsPerSecond, 1)
        let steps: [Double] = [
            0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300
        ]
        return steps.first { $0 >= target } ?? 300
    }

    // MARK: - Tracks

    private func drawRows(_ layout: CanvasLayout) {
        let clipRenderer = TimelineClipRenderer(
            bounds: bounds,
            duration: duration,
            selectedClipID: selectedClipID,
            frameRate: frameRate,
            assetURLs: assetURLs,
            sequenceNames: sequenceNames
        )
        for (index, track) in tracks.enumerated() {
            let rowRect = layout.rowRect(index)
            guard !rowRect.isNull else { continue }
            let isSelected = track.id == selectedTrackID
            (isSelected ? Palette.rowSelected : Palette.rowBackground).setFill()
            NSBezierPath(
                roundedRect: rowRect,
                xRadius: 7,
                yRadius: 7
            ).fill()

            drawGrid(in: rowRect, layout: layout)
            TimelineTrackHeaderRenderer(
                tracks: tracks,
                selectedTrackID: selectedTrackID
            ).draw(
                track,
                index: index,
                rowRect: rowRect,
                layout: layout,
                isSelected: isSelected
            )
            for clip in track.clips {
                clipRenderer.draw(
                    clip,
                    in: rowRect,
                    layout: layout,
                    isAudio: track.kind == .audio
                )
            }
        }
    }

    private func drawGrid(in rowRect: CGRect, layout: CanvasLayout) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rowRect, xRadius: 7, yRadius: 7).addClip()
        Palette.grid.setFill()
        let step = Self.rulerStep(pixelsPerSecond: layout.pixelsPerSecond)
        var second = (layout.scrollSeconds / step).rounded(.down) * step
        while second <= layout.scrollSeconds + layout.visibleSeconds + step {
            let gridX = layout.x(for: second)
            if gridX >= layout.timelineMinX {
                CGRect(
                    x: gridX - 0.5,
                    y: rowRect.minY,
                    width: 1,
                    height: rowRect.height
                ).fill()
            }
            second += step
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - Direct manipulation

    // MARK: - Overlays

    private func drawMarkers(_ layout: CanvasLayout) {
        for marker in markers {
            let markerX = layout.x(for: marker.time)
            guard
                markerX >= layout.timelineMinX,
                markerX <= layout.timelineMaxX
            else { continue }
            Palette.marker(marker.color).setFill()
            let path = NSBezierPath()
            path.move(to: CGPoint(x: markerX - 5, y: CanvasLayout.rulerHeight - 1))
            path.line(to: CGPoint(x: markerX + 5, y: CanvasLayout.rulerHeight - 1))
            path.line(to: CGPoint(x: markerX, y: CanvasLayout.rulerHeight + 7))
            path.close()
            path.fill()
        }
    }

    private func drawDragPreview(_ layout: CanvasLayout) {
        guard let dragPreview else { return }
        guard
            let trackIndex = tracks.firstIndex(where: {
                $0.clips.contains { $0.id == dragPreview.clipID }
            })
        else {
            return
        }
        let rowRect = layout.rowRect(trackIndex)
        let clip = tracks[trackIndex].clips.first { $0.id == dragPreview.clipID }
        guard let clip else { return }
        let startX = layout.x(
            for: layout.seconds(of: clip.destRange.start) + dragPreview.deltaSeconds
        )
        let endX = layout.x(
            for: layout.seconds(of: clip.destRange.end) + dragPreview.deltaSeconds
        )
        Palette.ghostFill.setFill()
        Palette.ghostStroke.setStroke()
        let rect = CGRect(
            x: startX,
            y: rowRect.minY + 6,
            width: max(endX - startX, 4),
            height: rowRect.height - 12
        )
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        path.lineWidth = 1
        path.fill()
        path.stroke()
    }

    private func drawEditLine(_ layout: CanvasLayout) {
        let lineX = layout.x(for: editTime)
        guard
            lineX >= layout.timelineMinX - 1,
            lineX <= layout.timelineMaxX + 1
        else {
            return
        }
        Palette.editLine.setFill()
        CGRect(
            x: lineX - 0.75,
            y: CanvasLayout.rulerHeight - 2,
            width: 1.5,
            height: bounds.height - CanvasLayout.rulerHeight
        ).fill()
        let head = NSBezierPath()
        head.move(to: CGPoint(x: lineX - 6, y: CanvasLayout.rulerHeight - 10))
        head.line(to: CGPoint(x: lineX + 6, y: CanvasLayout.rulerHeight - 10))
        head.line(to: CGPoint(x: lineX, y: CanvasLayout.rulerHeight))
        head.close()
        head.fill()
    }
}
