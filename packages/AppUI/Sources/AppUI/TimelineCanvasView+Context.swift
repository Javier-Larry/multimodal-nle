import AppKit
import TimelineCore

extension TimelineCanvasNSView {
    @objc func contextMenuAction(_ sender: NSMenuItem) {
        guard let clipID = contextClipID else { return }
        switch sender.tag {
        case 1:
            model?.splitSelectedClipAtPlayhead()
        case 2:
            model?.deleteSelectedClip()
        case 9:
            model?.splitClip(clipID, at: contextSeconds)
        default:
            focusInspector(tag: sender.tag)
        }
    }

    private func focusInspector(tag: Int) {
        switch tag {
        case 3:
            model?.focusInspector(.basic)
        case 4:
            model?.focusInspector(.motion)
        case 5:
            model?.focusInspector(.color)
        case 6:
            model?.focusInspector(.key)
        case 7:
            model?.focusInspector(.mask)
        case 8:
            model?.focusInspector(.audio)
        default:
            break
        }
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        addContextItem(menu, title: "在播放头分割", tag: 1)
        addContextItem(menu, title: "在点击处分割", tag: 9)
        addContextItem(menu, title: "删除并收起", tag: 2)
        menu.addItem(.separator())
        addContextItem(menu, title: "变速", tag: 3)
        addContextItem(menu, title: "动画", tag: 4)
        addContextItem(menu, title: "调色", tag: 5)
        addContextItem(menu, title: "抠像", tag: 6)
        addContextItem(menu, title: "遮罩", tag: 7)
        addContextItem(menu, title: "音频", tag: 8)
        return menu
    }

    private func addContextItem(_ menu: NSMenu, title: String, tag: Int) {
        let item = NSMenuItem(
            title: title,
            action: #selector(contextMenuAction(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.tag = tag
        menu.addItem(item)
    }

    func updateDropTarget(_ sender: NSDraggingInfo) {
        guard
            let raw = sender.draggingPasteboard.string(forType: .string),
            UUID(uuidString: raw) != nil
        else {
            dropTarget = nil
            return
        }
        let point = convert(sender.draggingLocation, from: nil)
        let layout = makeLayout()
        for (index, track) in tracks.enumerated() {
            let row = layout.rowRect(index)
            guard row.contains(point), track.kind == .video else { continue }
            let seconds = layout.snappedSeconds(
                atX: point.x,
                edges: snapEdges,
                snap: snappingEnabled
            )
            dropTarget = CanvasDropTarget(
                trackID: track.id,
                rowIndex: index,
                seconds: max(seconds, 0)
            )
            needsDisplay = true
            return
        }
        dropTarget = nil
        needsDisplay = true
    }
}
