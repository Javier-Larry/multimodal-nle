import AppKit
import SwiftUI
import TimelineCore

/// Bridges the AppKit canvas into SwiftUI.
///
/// The canvas is deliberately dumb: it renders whatever the model holds and
/// reports clicks back. All edit semantics stay in `TimelineDemoModel`.
struct TimelineCanvasRepresentable: NSViewRepresentable {
    @ObservedObject var model: TimelineDemoModel

    func makeNSView(context: Context) -> TimelineCanvasNSView {
        let canvas = TimelineCanvasNSView()
        canvas.sync(with: model)
        return canvas
    }

    func updateNSView(_ canvas: TimelineCanvasNSView, context: Context) {
        canvas.sync(with: model)
        canvas.needsDisplay = true
    }
}

/// Custom-drawn timeline: ruler, two tracks, clip rectangles, and the edit line.
///
/// NSView instead of SwiftUI shapes because the timeline is the hot path and
/// will grow scrolling, zooming, and frame-level precision.
@MainActor
final class TimelineCanvasNSView: NSView {
    var videoClips: [Clip] = []
    var audioClips: [Clip] = []
    var selectedClipID: ClipID?
    var editTime: Double = 0
    var duration: Double = 24
    var onSelect: ((ClipID) -> Void)?
    var onEditTimeChange: ((Double) -> Void)?

    private var isDraggingEdit = false

    override var isFlipped: Bool { true }
    /// The canvas must stay non-opaque. As an opaque platform view its backing
    /// store painted over SwiftUI content above the canvas.
    override var isOpaque: Bool { false }

    func sync(with model: TimelineDemoModel) {
        videoClips = model.videoClips
        audioClips = model.audioClips
        selectedClipID = model.selectedClipID
        editTime = model.editTime
        duration = model.timelineDuration
        onSelect = { [weak model] id in model?.selectClip(id) }
        onEditTimeChange = { [weak model] time in model?.setEditTime(time) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        Palette.background.setFill()
        bounds.fill()

        TimelineCanvasRenderer(
            bounds: bounds,
            duration: duration,
            videoClips: videoClips,
            audioClips: audioClips,
            selectedClipID: selectedClipID,
            editTime: editTime
        ).draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - Interaction

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let layout = CanvasLayout(bounds: bounds, duration: duration)
        let lineX = layout.x(for: editTime)
        let lastRowBottom = layout.rowRect(1).maxY
        let nearLine = abs(point.x - lineX) <= 6 && point.y <= lastRowBottom

        if point.y <= CanvasLayout.rulerHeight || nearLine {
            isDraggingEdit = true
            updateEditTime(at: point, layout: layout)
        } else if let id = clipID(at: point, layout: layout) {
            onSelect?(id)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggingEdit else { return }
        let point = convert(event.locationInWindow, from: nil)
        updateEditTime(at: point, layout: CanvasLayout(bounds: bounds, duration: duration))
    }

    override func mouseUp(with event: NSEvent) {
        isDraggingEdit = false
    }

    override func resetCursorRects() {
        addCursorRect(
            CGRect(x: 0, y: 0, width: bounds.width, height: CanvasLayout.rulerHeight),
            cursor: .crosshair
        )
    }

    private func updateEditTime(at point: CGPoint, layout: CanvasLayout) {
        let raw = layout.seconds(atX: point.x)
        let snapped = (raw * 2).rounded() / 2
        let upperBound = max(duration - 2, 0)
        let clamped = min(max(snapped, 0), upperBound)
        editTime = clamped
        needsDisplay = true
        onEditTimeChange?(clamped)
    }

    private func clipID(at point: CGPoint, layout: CanvasLayout) -> ClipID? {
        let rows: [(clips: [Clip], index: Int)] = [(videoClips, 0), (audioClips, 1)]
        for row in rows {
            let rowRect = layout.rowRect(row.index)
            guard rowRect.contains(point) else { continue }
            for clip in row.clips {
                let startX = layout.x(for: clip.destRange.start)
                let endX = layout.x(for: clip.destRange.end)
                let rect = CGRect(
                    x: startX,
                    y: rowRect.minY,
                    width: max(endX - startX, 1),
                    height: rowRect.height
                )
                if rect.contains(point) {
                    return clip.id
                }
            }
        }
        return nil
    }
}
