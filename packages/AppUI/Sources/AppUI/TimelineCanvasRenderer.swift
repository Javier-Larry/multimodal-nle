import AppKit
import TimelineCore

/// A transient drag preview owned by the canvas, never by the model.
struct CanvasDragPreview: Equatable {
    let clipID: ClipID
    let deltaSeconds: Double
    let isSlip: Bool
}

/// Draws the ruler, rows, markers, drag preview, and edit line for one frame.
///
/// Stateless by design: the view owns interaction and passes in a snapshot, so
/// rendering cannot accidentally mutate the timeline.
struct TimelineCanvasRenderer {
    let bounds: CGRect
    let duration: Double
    let videoClips: [Clip]
    let audioClips: [Clip]
    let selectedClipID: ClipID?
    let editTime: Double
    var trackHeights: [CGFloat] = [72, 72]
    var markers: [Marker] = []
    var tool: TimelineDemoModel.CanvasTool = .select
    var dragPreview: CanvasDragPreview?

    func draw() {
        let layout = CanvasLayout(
            bounds: bounds,
            duration: duration,
            trackHeights: trackHeights
        )
        drawRuler(layout)
        drawRows(layout)
        drawMarkers(layout)
        drawDragPreview(layout)
        drawEditLine(layout)
    }

    // MARK: - Ruler

    private func drawRuler(_ layout: CanvasLayout) {
        Palette.panel.setFill()
        CGRect(x: 0, y: 0, width: bounds.width, height: CanvasLayout.rulerHeight).fill()

        let labelAttributes = CanvasText.attributes(size: 9, weight: .medium, color: Palette.dimText)
        let seconds = Int(duration.rounded())
        for second in 0...max(seconds, 0) {
            let tickX = layout.x(for: Double(second))
            let isMajor = second.isMultiple(of: 2)
            let tickHeight: CGFloat = isMajor ? 8 : 4
            Palette.tick.setFill()
            CGRect(
                x: tickX - 0.5,
                y: CanvasLayout.rulerHeight - tickHeight,
                width: 1,
                height: tickHeight
            ).fill()

            guard isMajor else { continue }
            let label = "\(second)s" as NSString
            let size = label.size(withAttributes: labelAttributes)
            let labelX = min(max(tickX + 3, CanvasLayout.headerWidth), bounds.maxX - size.width - 2)
            label.draw(
                at: CGPoint(x: labelX, y: CanvasLayout.rulerHeight - 19),
                withAttributes: labelAttributes
            )
        }

        ("时间轴" as NSString).draw(
            at: CGPoint(x: 10, y: 9),
            withAttributes: labelAttributes
        )
    }

    // MARK: - Tracks

    private func drawRows(_ layout: CanvasLayout) {
        let rows: [Row] = [
            Row(clips: videoClips, index: 0, label: "V1", kind: "视频"),
            Row(clips: audioClips, index: 1, label: "A1", kind: "音频")
        ]
        let clipRenderer = TimelineClipRenderer(
            bounds: bounds,
            duration: duration,
            selectedClipID: selectedClipID
        )
        for row in rows {
            let rowRect = layout.rowRect(row.index)
            let path = NSBezierPath(roundedRect: rowRect, xRadius: 8, yRadius: 8)
            Palette.rowBackground.setFill()
            path.fill()

            drawGrid(in: rowRect, layout: layout, clipPath: path)
            drawTrackHeader(row, rowRect: rowRect)
            for clip in row.clips {
                clipRenderer.draw(clip, in: rowRect, layout: layout, isAudio: row.index == 1)
            }

            // A faint bottom edge signals the resize handle.
            Palette.grid.setFill()
            CGRect(
                x: rowRect.minX,
                y: rowRect.maxY - 0.5,
                width: rowRect.width,
                height: 1
            ).fill()
        }
    }

    private func drawGrid(in rowRect: CGRect, layout: CanvasLayout, clipPath: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState()
        clipPath.addClip()
        Palette.grid.setFill()
        for second in stride(from: 0, through: Int(duration.rounded()), by: 2) {
            let gridX = layout.x(for: Double(second))
            CGRect(x: gridX - 0.5, y: rowRect.minY, width: 1, height: rowRect.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawTrackHeader(_ row: Row, rowRect: CGRect) {
        (row.label as NSString).draw(
            at: CGPoint(x: 12, y: rowRect.minY + 14),
            withAttributes: CanvasText.attributes(
                size: 11,
                weight: .semibold,
                color: Palette.primaryText
            )
        )
        (row.kind as NSString).draw(
            at: CGPoint(x: 12, y: rowRect.minY + 31),
            withAttributes: CanvasText.attributes(
                size: 9,
                weight: .regular,
                color: Palette.dimText
            )
        )
    }

    // MARK: - Markers

    private func drawMarkers(_ layout: CanvasLayout) {
        for marker in markers {
            let markerX = layout.x(for: marker.time)
            let color = Palette.marker(marker.color)

            let diamond = NSBezierPath()
            diamond.move(to: CGPoint(x: markerX, y: CanvasLayout.rulerHeight - 15))
            diamond.line(to: CGPoint(x: markerX + 5, y: CanvasLayout.rulerHeight - 10))
            diamond.line(to: CGPoint(x: markerX, y: CanvasLayout.rulerHeight - 5))
            diamond.line(to: CGPoint(x: markerX - 5, y: CanvasLayout.rulerHeight - 10))
            diamond.close()
            color.setFill()
            diamond.fill()

            let line = NSBezierPath()
            line.move(to: CGPoint(x: markerX, y: CanvasLayout.rulerHeight))
            line.line(to: CGPoint(x: markerX, y: layout.lastRowMaxY))
            line.setLineDash([3, 4], count: 2, phase: 0)
            color.withAlphaComponent(0.35).setStroke()
            line.lineWidth = 1
            line.stroke()
        }
    }

    // MARK: - Drag preview

    private func drawDragPreview(_ layout: CanvasLayout) {
        guard let dragPreview else { return }
        let rows: [(clips: [Clip], index: Int)] = [(videoClips, 0), (audioClips, 1)]
        guard
            let row = rows.first(where: { $0.clips.contains { $0.id == dragPreview.clipID } }),
            let clip = row.clips.first(where: { $0.id == dragPreview.clipID })
        else { return }

        let rowRect = layout.rowRect(row.index)
        let startX = layout.x(for: clip.destRange.start)
        let endX = layout.x(for: clip.destRange.end)
        let offset = dragPreview.isSlip
            ? 0
            : layout.x(for: layout.seconds(of: clip.destRange.start) + dragPreview.deltaSeconds) - startX

        let rect = CGRect(
            x: startX + offset + 1,
            y: rowRect.minY + 6,
            width: max(endX - startX - 2, 6),
            height: rowRect.height - 12
        ).intersection(rowRect)

        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        Palette.ghostFill.setFill()
        path.fill()
        Palette.ghostStroke.setStroke()
        path.lineWidth = 1.5
        path.setLineDash([4, 3], count: 2, phase: 0)
        path.stroke()

        let sign = dragPreview.deltaSeconds >= 0 ? "+" : ""
        let verb = dragPreview.isSlip ? "滑移" : "移动"
        let label = String(format: "%@ %@%.1fs", verb, sign, dragPreview.deltaSeconds)
        let attributes = CanvasText.attributes(
            size: 10,
            weight: .semibold,
            color: Palette.primaryText
        )
        let text = label as NSString
        let size = text.size(withAttributes: attributes)
        let badge = CGRect(
            x: rect.midX - size.width / 2 - 6,
            y: rect.midY - 9,
            width: size.width + 12,
            height: 18
        )
        let badgePath = NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4)
        Palette.panel.withAlphaComponent(0.92).setFill()
        badgePath.fill()
        text.draw(at: CGPoint(x: badge.minX + 6, y: badge.minY + 3), withAttributes: attributes)
    }

    // MARK: - Edit line

    private func drawEditLine(_ layout: CanvasLayout) {
        let lineX = layout.x(for: editTime)
        let top: CGFloat = 26
        let bottom = layout.lastRowMaxY + 6

        Palette.editLine.setFill()
        CGRect(x: lineX - 0.75, y: top, width: 1.5, height: bottom - top).fill()

        let handle = NSBezierPath()
        handle.move(to: CGPoint(x: lineX - 5, y: 18))
        handle.line(to: CGPoint(x: lineX + 5, y: 18))
        handle.line(to: CGPoint(x: lineX, y: top))
        handle.close()
        handle.fill()

        let bubble = bubbleRect(for: lineX)
        let bubblePath = NSBezierPath(roundedRect: bubble, xRadius: 4, yRadius: 4)
        Palette.bubbleFill.setFill()
        bubblePath.fill()
        Palette.editLine.setStroke()
        bubblePath.lineWidth = 1
        bubblePath.stroke()

        let text = String(format: "%.1fs", editTime) as NSString
        let attributes = CanvasText.attributes(size: 9, weight: .semibold, color: Palette.editLine)
        let size = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(x: bubble.midX - size.width / 2, y: bubble.minY + 3),
            withAttributes: attributes
        )
    }

    private func bubbleRect(for lineX: CGFloat) -> CGRect {
        let width: CGFloat = 46
        let clampedX = min(max(lineX - width / 2, 2), bounds.maxX - width - 2)
        return CGRect(x: clampedX, y: 1, width: width, height: 16)
    }

    private struct Row {
        let clips: [Clip]
        let index: Int
        let label: String
        let kind: String
    }
}
