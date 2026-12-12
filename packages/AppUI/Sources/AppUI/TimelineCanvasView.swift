import AppKit
import SwiftUI
import TimelineCore

/// Trim edge preview while dragging.
struct CanvasTrimPreview: Equatable {
    let clipID: ClipID
    let edge: TimelineDemoModel.TrimEdge
    let seconds: Double
}

/// Row and time under a media-pool drag.
struct CanvasDropTarget: Equatable {
    let trackID: TrackID
    let rowIndex: Int
    let seconds: Double
}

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
        case trim(clipID: ClipID, edge: TimelineDemoModel.TrimEdge)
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
    var sequenceNames: [SequenceID: String] = [:]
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
    var onTrim: ((ClipID, TimelineDemoModel.TrimEdge, Double) -> Void)?
    var onDropAsset: ((AssetID, Double, TrackID) -> Void)?
    var onOpenNested: ((ClipID) -> Void)?

    var dragSession: DragSession = .none
    var dragPreview: CanvasDragPreview?
    var trimPreview: CanvasTrimPreview?
    var dropTarget: CanvasDropTarget?
    weak var model: TimelineDemoModel?
    var contextClipID: ClipID?
    var contextSeconds: Double = 0

    override var isFlipped: Bool { true }
    /// The canvas must stay non-opaque. As an opaque platform view its backing
    /// store painted over SwiftUI content above the canvas.
    override var isOpaque: Bool { false }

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
            trimPreview: trimPreview,
            dropTarget: dropTarget,
            pixelsPerSecond: pixelsPerSecond,
            scrollSeconds: scrollSeconds,
            frameRate: frameRate,
            assetURLs: assetURLs,
            sequenceNames: sequenceNames
        ).draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let layout = makeLayout()

        if handleTrackResize(at: point, layout: layout) { return }
        if handleHeaderButtons(at: point, layout: layout) { return }
        if handleTrimStart(at: point, layout: layout) { return }
        if handleRulerClick(event: event, at: point, layout: layout) { return }
        if handleTrackHeader(at: point, layout: layout) { return }
        if handleEditLine(at: point, layout: layout) { return }
        guard let hit = clipHit(at: point, layout: layout) else { return }
        if event.clickCount == 2, hit.clip.sourceKind == .sequence {
            onSelectTrack?(hit.trackID)
            onSelect?(hit.clip.id)
            onOpenNested?(hit.clip.id)
            return
        }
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
        case let .trim(clipID, edge):
            let seconds = layout.snappedSeconds(
                atX: point.x,
                edges: snapEdges,
                snap: snappingEnabled
            )
            trimPreview = CanvasTrimPreview(
                clipID: clipID,
                edge: edge,
                seconds: seconds
            )
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let delta = dragPreview?.deltaSeconds ?? 0
        let isSlip = dragPreview?.isSlip ?? false
        let trim = trimPreview
        dragPreview = nil
        trimPreview = nil
        dragSession = .none
        needsDisplay = true

        if let trim {
            onTrim?(trim.clipID, trim.edge, trim.seconds)
            return
        }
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerForDraggedTypes([.string])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
        return dropTarget == nil ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDropTarget(sender)
        return dropTarget == nil ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        dropTarget = nil
        needsDisplay = true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTarget != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard
            let target = dropTarget,
            let raw = sender.draggingPasteboard.string(forType: .string),
            let uuid = UUID(uuidString: raw)
        else {
            dropTarget = nil
            return false
        }
        dropTarget = nil
        needsDisplay = true
        onDropAsset?(AssetID(rawValue: uuid), target.seconds, target.trackID)
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let layout = makeLayout()
        guard let hit = clipHit(at: point, layout: layout) else {
            return nil
        }
        model?.selectClip(hit.clip.id)
        contextClipID = hit.clip.id
        contextSeconds = layout.seconds(atX: point.x)
        return contextMenu()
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

}
