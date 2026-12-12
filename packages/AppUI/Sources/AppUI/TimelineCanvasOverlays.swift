import AppKit

extension TimelineCanvasRenderer {
    func drawTrimPreview(_ layout: CanvasLayout) {
        guard let trimPreview else { return }
        guard
            let index = tracks.firstIndex(where: {
                $0.clips.contains { $0.id == trimPreview.clipID }
            })
        else {
            return
        }
        let row = layout.rowRect(index)
        let trimX = layout.x(for: trimPreview.seconds)
        Palette.selection.setFill()
        CGRect(x: trimX - 1, y: row.minY, width: 2, height: row.height).fill()
        let cap = CGRect(x: trimX - 4, y: row.minY + 4, width: 8, height: 18)
        NSBezierPath(roundedRect: cap, xRadius: 3, yRadius: 3).fill()
    }

    func drawDropTarget(_ layout: CanvasLayout) {
        guard let dropTarget else { return }
        let row = layout.rowRect(dropTarget.rowIndex)
        guard !row.isNull else { return }
        Palette.sharedDrop.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: row, xRadius: 6, yRadius: 6).fill()
        let dropX = layout.x(for: dropTarget.seconds)
        Palette.selection.setFill()
        CGRect(x: dropX - 1, y: row.minY, width: 2, height: row.height).fill()
    }

    func drawEmptyHint(_ layout: CanvasLayout) {
        guard tracks.allSatisfy({ $0.clips.isEmpty }) else { return }
        let text = "把媒体拖到这里，或点右上角「导入」"
        let attributes = CanvasText.attributes(
            size: 12,
            weight: .medium,
            color: Palette.dimText
        )
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: CGPoint(
                x: (bounds.width + CanvasLayout.headerWidth) / 2 - size.width / 2,
                y: CanvasLayout.rowTop + 40
            ),
            withAttributes: attributes
        )
        _ = layout
    }

}
