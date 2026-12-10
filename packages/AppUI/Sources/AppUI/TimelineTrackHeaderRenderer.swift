import AppKit
import TimelineCore

/// Draws the fixed-height track header: badge, name, and M/L/H controls.
@MainActor
struct TimelineTrackHeaderRenderer {
    let tracks: [Track]
    let selectedTrackID: TrackID?

    func draw(
        _ track: Track,
        index: Int,
        rowRect: CGRect,
        layout: CanvasLayout,
        isSelected: Bool
    ) {
        let headerRect = CGRect(
            x: 0,
            y: rowRect.minY,
            width: CanvasLayout.headerWidth - 6,
            height: rowRect.height
        )
        (isSelected ? Palette.rowSelected : Palette.headerBackground).setFill()
        NSBezierPath(
            roundedRect: headerRect,
            xRadius: 7,
            yRadius: 7
        ).fill()

        drawBadge(track, rowRect: rowRect)
        drawName(track, rowRect: rowRect)

        let buttons = layout.headerButtons(index: index)
        drawButton("M", rect: buttons.mute, active: track.isMuted, tint: .systemRed)
        drawButton("L", rect: buttons.lock, active: track.isLocked, tint: .systemOrange)
        drawButton("H", rect: buttons.hide, active: track.isHidden, tint: .systemGray)
    }

    private func drawBadge(_ track: Track, rowRect: CGRect) {
        let accent = track.kind == .video
            ? NSColor(srgbRed: 0.35, green: 0.56, blue: 0.96, alpha: 1)
            : NSColor(srgbRed: 0.2, green: 0.78, blue: 0.58, alpha: 1)
        accent.setFill()
        NSBezierPath(
            roundedRect: CGRect(
                x: 8,
                y: rowRect.minY + 10,
                width: 30,
                height: 18
            ),
            xRadius: 4,
            yRadius: 4
        ).fill()
        (TrackLabeling.label(for: track, in: tracks) as NSString).draw(
            at: CGPoint(x: 15, y: rowRect.minY + 13),
            withAttributes: CanvasText.attributes(
                size: 10,
                weight: .bold,
                color: .white
            )
        )
    }

    private func drawName(_ track: Track, rowRect: CGRect) {
        let name = track.name.isEmpty
            ? (track.kind == .video ? "视频轨" : "音频轨")
            : track.name
        (name as NSString).draw(
            at: CGPoint(x: 46, y: rowRect.minY + 13),
            withAttributes: CanvasText.attributes(
                size: 10,
                weight: .medium,
                color: Palette.primaryText
            )
        )
        let subtitle = "\(track.clips.count) 个片段"
        (subtitle as NSString).draw(
            at: CGPoint(x: 12, y: rowRect.minY + 36),
            withAttributes: CanvasText.attributes(
                size: 9,
                weight: .regular,
                color: Palette.dimText
            )
        )
    }

    private func drawButton(
        _ title: String,
        rect: CGRect,
        active: Bool,
        tint: NSColor
    ) {
        (active ? tint.withAlphaComponent(0.85) : NSColor.white.withAlphaComponent(0.08))
            .setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        (title as NSString).draw(
            at: CGPoint(x: rect.midX - 3, y: rect.midY - 5),
            withAttributes: CanvasText.attributes(
                size: 8,
                weight: .bold,
                color: active ? .white : Palette.dimText
            )
        )
    }
}
