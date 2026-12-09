import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// The canvas tool decides what a click on a clip does. It is UI state and
    /// therefore not part of the undo snapshot.
    public enum CanvasTool: String, CaseIterable, Identifiable, Sendable {
        case select
        case razor

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .select: "选择"
            case .razor: "剃刀"
            }
        }

        public var hint: String {
            switch self {
            case .select: "点选片段；Option+拖动移动片段，Option+Shift+拖动滑移内容。"
            case .razor: "点击片段内部切开，左右两段各自保留/获得 ID。"
            }
        }
    }

    public var markers: [Marker] {
        project.sequences
            .first { $0.id == sequenceID }?
            .markers ?? []
    }

    public var canvasHeight: CGFloat {
        CanvasLayout.rowTop
            + videoTrackHeight
            + CanvasLayout.rowGap
            + audioTrackHeight
            + 10
    }

    /// Splits a clip at a canvas time. The razor requires a point strictly
    /// inside the clip, matching the L1 split invariant.
    public func splitClip(_ clipID: ClipID, at seconds: Double) {
        let time = halfSecond(seconds)
        guard let clip = (videoClips + audioClips).first(where: { $0.id == clipID }) else {
            fail("找不到要切开的片段。")
            return
        }
        guard clip.destRange.start < time, time < clip.destRange.end else {
            fail("剃刀点必须落在片段内部。")
            return
        }

        _ = commit(
            { try $0.splittingClip(clipID, at: time) },
            success: "已在 \(secondsText(time)) 切开片段。"
        )
    }

    @discardableResult
    public func slideSelectedClip(by seconds: Double) -> Bool {
        guard let clip = selectedClip else {
            fail("先选中一个片段再移动。")
            return false
        }
        let delta = halfSecond(seconds)
        guard delta != .zero else { return false }

        do {
            let destination = try clip.destRange.start + delta
            return commit(
                { try $0.slidingClip(clip.id, to: destination) },
                success: "已把片段移动到 \(secondsText(destination))。"
            )
        } catch {
            fail("移动失败：时间计算溢出。")
            return false
        }
    }

    @discardableResult
    public func slipSelectedClip(by seconds: Double) -> Bool {
        guard let clip = selectedClip else {
            fail("先选中一个片段再滑移。")
            return false
        }
        let delta = halfSecond(seconds)
        guard delta != .zero else { return false }

        let assetRange = assetDurations[clip.assetID].flatMap {
            try? TimeRange(start: .zero, end: $0)
        }
        return commit(
            { try $0.slippingClip(clip.id, by: delta, within: assetRange) },
            success: "已滑移片段内容 \(secondsText(delta))。"
        )
    }

    public func addMarker(at seconds: Double) {
        let time = halfSecond(seconds)
        let marker = Marker(time: time, name: "标记 \(markers.count + 1)")
        _ = commit(
            { try $0.addingMarker(marker, to: self.sequenceID) },
            success: "已在 \(secondsText(time)) 添加标记。"
        )
    }

    /// Removes every marker that sits exactly on the edit point.
    public func removeMarkers(near seconds: Double) {
        let time = halfSecond(seconds)
        let matching = markers.filter { $0.time == time }
        guard !matching.isEmpty else {
            fail("编辑点上没有标记。")
            return
        }

        _ = commit(
            { project in
                try matching.reduce(project) { partial, marker in
                    try partial.removingMarker(marker.id, from: self.sequenceID)
                }
            },
            success: "已清除 \(matching.count) 个标记。"
        )
    }

    /// Track height is a view preference, so it is deliberately excluded from
    /// undo snapshots and project JSON.
    public func setTrackHeight(_ height: CGFloat, forRow index: Int) {
        let clamped = min(max(height, 44), 140)
        switch index {
        case 0:
            videoTrackHeight = clamped
        case 1:
            audioTrackHeight = clamped
        default:
            break
        }
    }

    /// Central path for canvas-driven edits: snapshot once, apply once, and
    /// skip history when nothing changed or the edit threw.
    @discardableResult
    func commit(
        _ edit: (Project) throws -> Project,
        success: String
    ) -> Bool {
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            let updated = try edit(project)
            guard updated != project else {
                fail("这次操作没有改变时间轴。")
                return false
            }

            project = updated
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            syncTimelineDuration()
            rebuildPreview()
            succeed(success)
            return true
        } catch let error as TimelineEditError {
            fail(message(for: error))
            return false
        } catch {
            fail("操作失败：\(error)")
            return false
        }
    }

    /// The canvas snaps to half seconds; keep the exact rational instead of
    /// rounding again, so what the user sees is what L1 executes.
    func halfSecond(_ seconds: Double) -> RationalTime {
        let halves = Int64((seconds * 2).rounded())
        return (try? RationalTime(num: halves, den: 2)) ?? .zero
    }
}
