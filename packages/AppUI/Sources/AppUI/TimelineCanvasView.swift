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

/// Custom-drawn timeline: ruler, tracks, clips, markers, and the edit line.
///
/// NSView instead of SwiftUI shapes because the timeline is the hot path and
/// will grow scrolling, zooming, and frame-level precision. Event overrides
/// stay here because Swift cannot override in an extension; helpers live in
/// `TimelineCanvasView+Interaction.swift`.
@MainActor
final class TimelineCanvasNSView: NSView {
    enum DragSession {
        case none
        case editLine
        case trackResize(index: Int, startY: CGFloat, startHeight: CGFloat)
        case slide(clipID: ClipID, startX: CGFloat)
        case slip(clipID: ClipID, startX: CGFloat)
    }

    struct ClipHit {
        let clip: Clip
        let rowIndex: Int
    }

    var videoClips: [Clip] = []
    var audioClips: [Clip] = []
    var selectedClipID: ClipID?
    var editTime: Double = 0
    var duration: Double = 24
    var videoTrackHeight: CGFloat = 72
    var audioTrackHeight: CGFloat = 72
    var tool: TimelineDemoModel.CanvasTool = .select
    var markers: [Marker] = []
    var onSelect: ((ClipID) -> Void)?
    var onEditTimeChange: ((Double) -> Void)?
    var onSplit: ((ClipID, Double) -> Void)?
    var onSlide: ((Double) -> Void)?
    var onSlip: ((Double) -> Void)?
    var onTrackHeightChange: ((Int, CGFloat) -> Void)?
    var onAddMarker: ((Double) -> Void)?

    var dragSession: DragSession = .none
    var dragPreview: CanvasDragPreview?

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
        videoTrackHeight = model.videoTrackHeight
        audioTrackHeight = model.audioTrackHeight
        markers = model.markers

        let toolChanged = tool != model.tool
        tool = model.tool
        if toolChanged {
            window?.invalidateCursorRects(for: self)
        }

        onSelect = { [weak model] id in model?.selectClip(id) }
        onEditTimeChange = { [weak model] time in model?.setEditTime(time) }
        onSplit = { [weak model] id, seconds in model?.splitClip(id, at: seconds) }
        onSlide = { [weak model] seconds in model?.slideSelectedClip(by: seconds) }
        onSlip = { [weak model] seconds in model?.slipSelectedClip(by: seconds) }
        onTrackHeightChange = { [weak model] index, height in
            model?.setTrackHeight(height, forRow: index)
        }
        onAddMarker = { [weak model] seconds in model?.addMarker(at: seconds) }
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
            editTime: editTime,
            trackHeights: trackHeights,
            markers: markers,
            tool: tool,
            dragPreview: dragPreview
        ).draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let layout = makeLayout()

        if handleTrackResize(at: point, layout: layout) { return }
        if handleRulerClick(event: event, at: point, layout: layout) { return }
        if handleEditLine(at: point, layout: layout) { return }
        guard let hit = clipHit(at: point, layout: layout) else { return }
        handleClipClick(hit, event: event, at: point, layout: layout)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let layout = makeLayout()

        switch dragSession {
        case .none:
            return
        case .editLine:
            updateEditTime(at: point, layout: layout)
        case let .trackResize(index, startY, startHeight):
            onTrackHeightChange?(index, startHeight + (point.y - startY))
        case let .slide(clipID, startX):
            dragPreview = preview(
                for: .slide(clipID: clipID, startX: startX),
                at: point,
                layout: layout
            )
            needsDisplay = true
        case let .slip(clipID, startX):
            dragPreview = preview(
                for: .slip(clipID: clipID, startX: startX),
                at: point,
                layout: layout
            )
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let delta = dragPreview?.deltaSeconds ?? 0
        let isSlip = dragPreview?.isSlip ?? false
        dragPreview = nil
        dragSession = .none
        needsDisplay = true

        guard delta != 0 else { return }
        if isSlip {
            onSlip?(delta)
        } else {
            onSlide?(delta)
        }
    }

    override func resetCursorRects() {
        addCursorRect(
            CGRect(x: 0, y: 0, width: bounds.width, height: CanvasLayout.rulerHeight),
            cursor: .crosshair
        )

        for index in trackHeights.indices {
            let row = makeLayout().rowRect(index)
            addCursorRect(
                CGRect(x: 0, y: row.maxY - 4, width: bounds.width, height: 7),
                cursor: .resizeUpDown
            )
            addCursorRect(
                CGRect(x: row.minX, y: row.minY, width: row.width, height: row.height - 7),
                cursor: tool == .razor ? .crosshair : .arrow
            )
        }
    }

    var trackHeights: [CGFloat] {
        [videoTrackHeight, audioTrackHeight]
    }

    func makeLayout() -> CanvasLayout {
        CanvasLayout(bounds: bounds, duration: duration, trackHeights: trackHeights)
    }
}
