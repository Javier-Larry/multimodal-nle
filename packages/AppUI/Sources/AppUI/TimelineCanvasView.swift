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
        case trackResize(trackID: TrackID, startY: CGFloat, startHeight: CGFloat)
        case slide(clipID: ClipID, startX: CGFloat)
        case slip(clipID: ClipID, startX: CGFloat)
    }

    struct ClipHit {
        let clip: Clip
        let trackID: TrackID
    }

    var tracks: [Track] = []
    var selectedTrackID: TrackID?
    var selectedClipID: ClipID?
    var editTime: Double = 0
    var duration: Double = 24
    var trackHeightsByID: [TrackID: CGFloat] = [:]
    var tool: TimelineDemoModel.CanvasTool = .select
    var markers: [Marker] = []
    var pixelsPerSecond: Double = 18
    var scrollSeconds: Double = 0
    var frameRate: Double = 30
    var assetURLs: [AssetID: URL] = [:]
    var snappingEnabled = true
    var onSelect: ((ClipID) -> Void)?
    var onSelectTrack: ((TrackID) -> Void)?
    var onEditTimeChange: ((Double) -> Void)?
    var onSplit: ((ClipID, Double) -> Void)?
    var onSlide: ((Double) -> Void)?
    var onSlip: ((Double) -> Void)?
    var onTrackHeightChange: ((TrackID, CGFloat) -> Void)?
    var onAddMarker: ((Double) -> Void)?
    var onToggleMute: ((TrackID) -> Void)?
    var onToggleLock: ((TrackID) -> Void)?
    var onToggleHidden: ((TrackID) -> Void)?
    var onZoomChange: ((Double) -> Void)?
    var onScrollChange: ((Double) -> Void)?

    var dragSession: DragSession = .none
    var dragPreview: CanvasDragPreview?

    override var isFlipped: Bool { true }
    /// The canvas must stay non-opaque. As an opaque platform view its backing
    /// store painted over SwiftUI content above the canvas.
    override var isOpaque: Bool { false }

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
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        Palette.background.setFill()
        bounds.fill()

        TimelineCanvasRenderer(
            bounds: bounds,
            duration: duration,
            tracks: tracks,
            selectedTrackID: selectedTrackID,
            selectedClipID: selectedClipID,
            editTime: editTime,
            trackHeights: trackHeights,
            markers: markers,
            tool: tool,
            dragPreview: dragPreview,
            pixelsPerSecond: pixelsPerSecond,
            scrollSeconds: scrollSeconds,
            frameRate: frameRate,
            assetURLs: assetURLs
        ).draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let layout = makeLayout()

        if handleTrackResize(at: point, layout: layout) { return }
        if handleHeaderButtons(at: point, layout: layout) { return }
        if handleRulerClick(event: event, at: point, layout: layout) { return }
        if handleTrackHeader(at: point, layout: layout) { return }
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
        case let .trackResize(trackID, startY, startHeight):
            onTrackHeightChange?(trackID, startHeight + (point.y - startY))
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

    override func scrollWheel(with event: NSEvent) {
        let layout = makeLayout()
        let horizontal = event.scrollingDeltaX
        let vertical = event.modifierFlags.contains(.shift)
            ? event.scrollingDeltaY
            : -event.scrollingDeltaY
        let delta = abs(horizontal) > abs(vertical) ? horizontal : vertical
        guard abs(delta) > 0.1 else { return }
        let next = scrollSeconds - Double(delta) / max(pixelsPerSecond, 1)
        applyScroll(next, layout: layout)
    }

    override func magnify(with event: NSEvent) {
        let layout = makeLayout()
        let point = convert(event.locationInWindow, from: nil)
        let anchorSeconds = layout.seconds(atX: point.x)
        let factor = 1 + event.magnification
        let nextZoom = min(max(pixelsPerSecond * factor, 4), 220)
        let offset = Double(point.x - CanvasLayout.headerWidth) / nextZoom
        pixelsPerSecond = nextZoom
        onZoomChange?(nextZoom)
        applyScroll(anchorSeconds - offset, layout: makeLayout())
        needsDisplay = true
    }

    private func applyScroll(_ seconds: Double, layout: CanvasLayout) {
        let maxScroll = max(duration - layout.visibleSeconds * 0.35, 0)
        let next = min(max(seconds, 0), maxScroll)
        scrollSeconds = next
        onScrollChange?(next)
        needsDisplay = true
    }

    override func resetCursorRects() {
        addCursorRect(
            CGRect(x: 0, y: 0, width: bounds.width, height: CanvasLayout.rulerHeight),
            cursor: .crosshair
        )

        for index in tracks.indices {
            let row = makeLayout().rowRect(index)
            addCursorRect(
                CGRect(x: 0, y: row.maxY - 4, width: bounds.width, height: 7),
                cursor: .resizeUpDown
            )
            addCursorRect(
                CGRect(x: 0, y: row.minY, width: CanvasLayout.headerWidth, height: row.height),
                cursor: .pointingHand
            )
            addCursorRect(
                CGRect(x: row.minX, y: row.minY, width: row.width, height: row.height - 7),
                cursor: tool == .razor ? .crosshair : .arrow
            )
        }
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
