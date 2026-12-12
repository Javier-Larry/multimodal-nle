import AppKit
import TimelineCore

/// Draws one clip: thumbnail strip for video, real peaks for audio, then
/// selection, labels, and effect badges.
@MainActor
struct TimelineClipRenderer {
    let bounds: CGRect
    let duration: Double
    let selectedClipID: ClipID?
    let frameRate: Double
    let assetURLs: [AssetID: URL]
    var sequenceNames: [SequenceID: String] = [:]

    func draw(
        _ clip: Clip,
        in rowRect: CGRect,
        layout: CanvasLayout,
        isAudio: Bool
    ) {
        let startX = layout.x(for: clip.destRange.start)
        let endX = layout.x(for: clip.destRange.end)
        var rect = CGRect(
            x: max(startX, layout.timelineMinX),
            y: rowRect.minY + 5,
            width: 0,
            height: rowRect.height - 10
        )
        rect.size.width = max(
            min(endX, layout.timelineMaxX) - rect.minX - 1,
            2
        )
        guard rect.width >= 2, rect.height > 8 else { return }

        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        drawFill(clip, rect: rect, path: path, isAudio: isAudio)
        if isAudio {
            drawWaveform(clip, rect: rect, path: path, layout: layout)
        } else {
            drawThumbnails(clip, rect: rect, path: path, layout: layout)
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
            drawTrimHandles(rect)
        }

        drawLabel(clip, rect: rect, layout: layout, isAudio: isAudio)
        TimelineClipBadgeRenderer().draw(clip: clip, rect: rect)
    }

    private func drawTrimHandles(_ rect: CGRect) {
        let height = min(rect.height * 0.45, 26)
        let originY = rect.midY - height / 2
        NSColor.white.setFill()
        for originX in [rect.minX + 2, rect.maxX - 5] {
            NSBezierPath(
                roundedRect: CGRect(x: originX, y: originY, width: 3, height: height),
                xRadius: 1.5,
                yRadius: 1.5
            ).fill()
        }
    }

    private func drawFill(
        _ clip: Clip,
        rect: CGRect,
        path: NSBezierPath,
        isAudio: Bool
    ) {
        let colors = isAudio ? Palette.audioFill : Palette.videoFill
        colors.0.setFill()
        path.fill()
        if let gradient = NSGradient(starting: colors.0, ending: colors.1) {
            gradient.draw(in: path, angle: -90)
        }
    }

    private func drawThumbnails(
        _ clip: Clip,
        rect: CGRect,
        path: NSBezierPath,
        layout: CanvasLayout
    ) {
        guard let url = assetURLs[clip.assetID] else { return }
        let tileWidth = max(rect.height * 16 / 9, 60)
        let originX = layout.x(for: clip.destRange.start)
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        var tileX = rect.minX
        while tileX < rect.maxX {
            let destOffset = max(Double(tileX - originX) / layout.pixelsPerSecond, 0)
            let sourceSeconds = layout.seconds(of: clip.sourceRange.start)
                + destOffset * speedRatio(clip)
            if let image = MediaPreviewCache.shared.thumbnail(
                assetID: clip.assetID,
                url: url,
                at: sourceSeconds
            ) {
                drawAspectFill(
                    image,
                    in: CGRect(
                        x: tileX,
                        y: rect.minY,
                        width: tileWidth,
                        height: rect.height
                    )
                )
            }
            tileX += tileWidth
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawAspectFill(_ image: NSImage, in rect: CGRect) {
        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let scale = max(
            rect.width / imageSize.width,
            rect.height / imageSize.height
        )
        let drawSize = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        let drawRect = CGRect(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(
            in: drawRect,
            from: .zero,
            operation: .sourceOver,
            fraction: 0.92
        )
    }

    private func drawWaveform(
        _ clip: Clip,
        rect: CGRect,
        path: NSBezierPath,
        layout: CanvasLayout
    ) {
        guard
            let url = assetURLs[clip.assetID],
            let peaks = MediaPreviewCache.shared.audioPeaks(
                assetID: clip.assetID,
                url: url
            ),
            !peaks.isEmpty
        else {
            drawCenterLine(rect: rect, path: path)
            return
        }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        Palette.waveform.setFill()
        let middle = rect.midY
        let maxHeight = rect.height - 16
        let sourceStart = layout.seconds(of: clip.sourceRange.start)
        let ratio = speedRatio(clip)
        let originX = layout.x(for: clip.destRange.start)
        var columnX = rect.minX + 2
        while columnX < rect.maxX - 2 {
            let destOffset = max(Double(columnX - originX) / layout.pixelsPerSecond, 0)
            let sourceSeconds = sourceStart + destOffset * ratio
            let index = min(Int(sourceSeconds * 50), peaks.count - 1)
            let amplitude = CGFloat(peaks[max(index, 0)])
            let height = max(maxHeight * amplitude, 1)
            CGRect(
                x: columnX,
                y: middle - height / 2,
                width: 1.4,
                height: height
            ).fill()
            columnX += 2
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCenterLine(rect: CGRect, path: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        Palette.waveform.withAlphaComponent(0.35).setFill()
        CGRect(
            x: rect.minX + 3,
            y: rect.midY - 0.5,
            width: rect.width - 6,
            height: 1
        ).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawLabel(
        _ clip: Clip,
        rect: CGRect,
        layout: CanvasLayout,
        isAudio: Bool
    ) {
        guard rect.width > 46 else { return }
        let name: String
        if clip.sourceKind == .text {
            name = "文字"
        } else if clip.sourceKind == .sequence {
            name = clip.nestedSequenceID
                .flatMap { sequenceNames[$0] }
                .map { "序列 · \($0)" } ?? "序列"
        } else if isAudio {
            name = "音频"
        } else {
            name = assetURLs[clip.assetID]?.lastPathComponent
                ?? (clip.sourceKind == .image ? "图片" : "片段")
        }
        let text = "\(name)  \(layout.shortTime(clip.destRange.start))"
        let label = CanvasText.label(
            text,
            size: 9,
            weight: .medium,
            color: Palette.clipText
        )
        let size = label.size()
        let background = CGRect(
            x: rect.minX + 2,
            y: rect.maxY - size.height - 6,
            width: min(size.width + 8, rect.width - 4),
            height: size.height + 3
        )
        NSColor.black.withAlphaComponent(0.42).setFill()
        NSBezierPath(
            roundedRect: background,
            xRadius: 3,
            yRadius: 3
        ).fill()
        label.draw(
            at: CGPoint(x: background.minX + 3, y: background.minY + 1)
        )
    }

    private func speedRatio(_ clip: Clip) -> Double {
        Double(clip.speed.num) / Double(clip.speed.den)
    }
}
