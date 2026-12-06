import AppKit
import TimelineCore

/// Draws a single clip rectangle plus its label, selection ring, and waveform.
struct TimelineClipRenderer {
    let bounds: CGRect
    let duration: Double
    let selectedClipID: ClipID?

    func draw(_ clip: Clip, in rowRect: CGRect, layout: CanvasLayout, isAudio: Bool) {
        let startX = layout.x(for: clip.destRange.start)
        let endX = layout.x(for: clip.destRange.end)
        var rect = CGRect(
            x: startX + 1,
            y: rowRect.minY + 6,
            width: max(endX - startX - 2, 6),
            height: rowRect.height - 12
        )
        rect = rect.intersection(rowRect)
        guard !rect.isNull, rect.width >= 2 else { return }

        let colors = isAudio ? Palette.audioFill : Palette.videoFill
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        colors.0.setFill()
        path.fill()
        if let gradient = NSGradient(starting: colors.0, ending: colors.1) {
            gradient.draw(in: path, angle: -90)
        }

        if isAudio {
            drawWaveform(in: rect, path: path)
        }

        Palette.clipBorder.setStroke()
        path.lineWidth = 1
        path.stroke()

        if clip.id == selectedClipID {
            let selection = NSBezierPath(
                roundedRect: rect.insetBy(dx: 1, dy: 1),
                xRadius: 4,
                yRadius: 4
            )
            Palette.selection.setStroke()
            selection.lineWidth = 2
            selection.stroke()
        }

        guard rect.width > 52 else { return }
        let label = "\(layout.shortTime(clip.destRange.start))–\(layout.shortTime(clip.destRange.end))"
        (label as NSString).draw(
            at: CGPoint(x: rect.minX + 7, y: rect.minY + 7),
            withAttributes: CanvasText.attributes(
                size: 9,
                weight: .medium,
                color: Palette.clipText
            )
        )
    }

    private func drawWaveform(in rect: CGRect, path: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        Palette.waveform.setFill()
        let middle = rect.midY
        let maxHeight = rect.height - 16
        var barX = rect.minX + 4
        while barX < rect.maxX - 4 {
            let phase = Double(barX - rect.minX) / Double(max(rect.width, 1))
            let amplitude = (sin(phase * 47) + sin(phase * 113) * 0.5 + 1.5) / 3
            let height = maxHeight * CGFloat(amplitude) * 0.9
            CGRect(x: barX, y: middle - height / 2, width: 1.5, height: height).fill()
            barX += 3
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
