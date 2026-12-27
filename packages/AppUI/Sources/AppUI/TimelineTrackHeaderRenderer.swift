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
        drawButton(
            track.isMuted ? "speaker.slash.fill" : "speaker.wave.1",
            rect: buttons.mute,
            active: track.isMuted,
            tint: InstrumentColor.danger.nsColor
        )
        drawButton(
            track.isLocked ? "lock.fill" : "lock.open",
            rect: buttons.lock,
            active: track.isLocked,
            tint: InstrumentColor.warning.nsColor
        )
        drawButton(
            track.isHidden ? "eye.slash.fill" : "eye",
            rect: buttons.hide,
            active: track.isHidden,
            tint: InstrumentColor.smoke.nsColor
        )
    }

    private func drawBadge(_ track: Track, rowRect: CGRect) {
        let accent = track.kind == .video
            ? InstrumentColor.mercury.nsColor
            : InstrumentColor.phosphor.nsColor
        let badgeRect = CGRect(
            x: 8,
            y: rowRect.minY + 10,
            width: 30,
            height: 18
        )
        let badge = NSBezierPath(roundedRect: badgeRect, xRadius: 4, yRadius: 4)
        accent.withAlphaComponent(0.18).setFill()
        badge.fill()
        accent.withAlphaComponent(0.58).setStroke()
        badge.lineWidth = 1
        badge.stroke()
        (TrackLabeling.label(for: track, in: tracks) as NSString).draw(
            at: CGPoint(x: 15, y: rowRect.minY + 13),
            withAttributes: CanvasText.attributes(
                size: 10,
                weight: .bold,
                color: accent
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
        _ symbol: String,
        rect: CGRect,
        active: Bool,
        tint: NSColor
    ) {
        (active ? tint.withAlphaComponent(0.24) : InstrumentColor.bone.nsColor.withAlphaComponent(0.06))
            .setFill()
        let button = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        button.fill()
        (active ? tint.withAlphaComponent(0.6) : InstrumentColor.edgeLight.nsColor.withAlphaComponent(0.3))
            .setStroke()
        button.lineWidth = 1
        button.stroke()
        let configuration = NSImage.SymbolConfiguration(
            pointSize: 9,
            weight: .semibold
        )
        guard
            let image = NSImage(
                systemSymbolName: symbol,
                accessibilityDescription: nil
            )?.withSymbolConfiguration(configuration)
        else {
            return
        }
        image.isTemplate = true
        (active ? tint : Palette.dimText).set()
        let side = min(rect.width, rect.height) - 4
        image.draw(
            in: CGRect(
                x: rect.midX - side / 2,
                y: rect.midY - side / 2,
                width: side,
                height: side
            )
        )
    }
}
