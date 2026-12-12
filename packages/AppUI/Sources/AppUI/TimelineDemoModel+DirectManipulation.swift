import Foundation
import TimelineCore

extension TimelineDemoModel {
    public enum TrimEdge: String, Sendable {
        case leading
        case trailing
    }

    public func focusInspector(_ tab: InspectorTab) {
        guard selectedClip != nil else {
            fail("先在时间轴上点一个片段。")
            return
        }
        page = .edit
        showsAssistant = false
        inspectorTab = tab
    }

    public func splitSelectedClipAtPlayhead() {
        guard let clip = selectedClip else {
            fail("先选中一个片段。")
            return
        }
        splitClip(clip.id, at: editTime)
    }

    /// Ripple delete keeps the timeline tight, matching the common short-video
    /// workflow. The clip range is the whole clip, so only it is removed.
    public func deleteSelectedClip() {
        guard
            let clip = selectedClip,
            let track = tracks.first(where: { $0.clips.contains { $0.id == clip.id } })
        else {
            fail("先选中一个片段。")
            return
        }
        _ = commit(
            {
                try $0.rippleDeletingRange(
                    clip.destRange,
                    in: self.sequenceID,
                    track: track.id
                )
            },
            success: "已删除片段并收起间隙。"
        )
        selectedClipID = nil
    }

    /// Trims one edge to a destination time. Source and destination stay in
    /// the clip's speed ratio; L1 rejects overlap or negative source frames.
    public func trimSelectedClip(edge: TrimEdge, to seconds: Double) {
        guard let selection = trimSelection() else {
            fail("先选中一个片段再修剪。")
            return
        }
        trimClip(
            selection.clip,
            edge: edge,
            target: halfSecond(seconds),
            track: selection.track,
            index: selection.index
        )
    }

    private struct TrimSelection {
        let clip: Clip
        let track: Track
        let index: Int
    }

    private func trimSelection() -> TrimSelection? {
        guard
            let clip = selectedClip,
            let track = tracks.first(where: { $0.clips.contains { $0.id == clip.id } }),
            let index = track.clips.firstIndex(where: { $0.id == clip.id })
        else {
            return nil
        }
        return TrimSelection(clip: clip, track: track, index: index)
    }

    private func trimClip(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        track: Track,
        index: Int
    ) {
        let context = StillTrimContext(
            frame: frameDuration,
            track: track,
            index: index,
            timelineEnd: timelineDurationTime
        )
        switch clip.sourceKind {
        case .sequence:
            applyNestedTrim(clip, edge: edge, target: target, context: context)
        case .video:
            trimVideoClip(clip, edge: edge, target: target, track: track, index: index)
        case .image, .text:
            applyStillTrim(clip, edge: edge, target: target, context: context)
        }
    }

    private func trimVideoClip(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        track: Track,
        index: Int
    ) {
        do {
            let ranges = try trimmedRanges(
                clip,
                edge: edge,
                target: target,
                track: track,
                index: index
            )
            _ = commit(
                {
                    try $0.trimmingClip(
                        clip.id,
                        sourceRange: ranges.source,
                        destRange: ranges.destination
                    )
                },
                success: edge == .leading ? "已修剪片段入点。" : "已修剪片段出点。"
            )
        } catch {
            fail("修剪失败：\(error)")
        }
    }

    private func trimmedRanges(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        track: Track,
        index: Int
    ) throws -> (source: TimeRange, destination: TimeRange) {
        let frame = frameDuration
        switch edge {
        case .leading:
            let sourceHead = try clip.speed.destinationDuration(
                forSource: clip.sourceRange.start
            )
            let earliest = try clip.destRange.start - sourceHead
            let minimum = max(previousEnd(track: track, index: index), earliest)
            let upper = try clip.destRange.end - frame
            let start = max(min(target, upper), minimum)
            let offset = try start - clip.destRange.start
            let sourceStart = try clip.sourceRange.start
                + clip.speed.sourceDuration(forDestination: offset)
            guard sourceStart >= .zero else {
                throw TimelineEditError.sourceRangeOutsideAsset
            }
            let sourceDuration = try clip.sourceRange.duration
                - clip.speed.sourceDuration(forDestination: offset)
            let destDuration = try clip.speed.destinationDuration(
                forSource: sourceDuration
            )
            return (
                try TimeRange(start: sourceStart, end: sourceStart + sourceDuration),
                try TimeRange(start: start, end: start + destDuration)
            )
        case .trailing:
            let start = clip.destRange.start
            let minimum = try start + frame
            let maximum = try trailingMaximum(
                clip,
                track: track,
                index: index
            )
            let end = min(max(target, minimum), maximum)
            let destDuration = try end - start
            let sourceDuration = try clip.speed.sourceDuration(
                forDestination: destDuration
            )
            return (
                try TimeRange(
                    start: clip.sourceRange.start,
                    end: clip.sourceRange.start + sourceDuration
                ),
                try TimeRange(start: start, end: end)
            )
        }
    }

    struct StillTrimContext {
        let frame: RationalTime
        let track: Track
        let index: Int
        let timelineEnd: RationalTime
    }

    private func applyStillTrim(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        context: StillTrimContext
    ) {
        let targetSeconds = Double(target.num) / Double(target.den)
        if targetSeconds > timelineDuration - 3 {
            timelineDuration = targetSeconds + 60
        }
        do {
            let ranges = try stillRanges(
                clip,
                edge: edge,
                target: target,
                context: context
            )
            _ = commit(
                {
                    try $0.trimmingClip(
                        clip.id,
                        sourceRange: ranges.source,
                        destRange: ranges.destination
                    )
                },
                success: edge == .leading ? "已修剪图片入点。" : "已修剪图片出点。"
            )
        } catch {
            fail("修剪失败：\(error)")
        }
    }

    private func stillRanges(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        context: StillTrimContext
    ) throws -> (source: TimeRange, destination: TimeRange) {
        let previous = previousEnd(track: context.track, index: context.index)
        let next = context.index + 1 < context.track.clips.count
            ? context.track.clips[context.index + 1].destRange.start
            : (try context.timelineEnd + RationalTime(num: 3600, den: 1))
        let destStart: RationalTime
        let destEnd: RationalTime
        switch edge {
        case .leading:
            destEnd = clip.destRange.end
            destStart = max(
                min(target, try destEnd - context.frame),
                previous
            )
        case .trailing:
            destStart = clip.destRange.start
            destEnd = min(
                max(target, try destStart + context.frame),
                next
            )
        }
        let duration = try destEnd - destStart
        let source = try TimeRange(start: .zero, end: duration)
        return (source, try TimeRange(start: destStart, end: destEnd))
    }

    private func trailingMaximum(
        _ clip: Clip,
        track: Track,
        index: Int
    ) throws -> RationalTime {
        let neighbor = nextStart(track: track, index: index)
        guard let assetEnd = assetDurations[clip.assetID] else {
            return neighbor
        }
        let sourceHandle = try assetEnd - clip.sourceRange.end
        let destinationHandle = try clip.speed.destinationDuration(
            forSource: sourceHandle
        )
        let assetLimit = try clip.destRange.end + destinationHandle
        return min(neighbor, assetLimit)
    }

    func previousEnd(track: Track, index: Int) -> RationalTime {
        index > 0 ? track.clips[index - 1].destRange.end : .zero
    }

    private func nextStart(track: Track, index: Int) -> RationalTime {
        index + 1 < track.clips.count
            ? track.clips[index + 1].destRange.start
            : timelineDurationTime
    }

    private var timelineDurationTime: RationalTime {
        (try? RationalTime(
            num: Int64((timelineDuration * 600).rounded()),
            den: 600
        )) ?? .zero
    }

    var frameDuration: RationalTime {
        (try? RationalTime(
            num: project.frameRate.den,
            den: project.frameRate.num
        )) ?? (try? RationalTime(num: 1, den: 30)) ?? .zero
    }

    /// Drag-and-drop from the media pool: the first drop replaces the synthetic
    /// sample, later drops insert exactly where the pointer landed.
    public func insertAsset(
        _ assetID: AssetID,
        at seconds: Double,
        trackID: TrackID
    ) {
        guard let duration = assetDurations[assetID] else {
            fail("这个素材还没有可用的时长。")
            return
        }
        let id = ClipID()
        if !isImportedTimeline {
            appendAssetToTimeline(assetID)
            return
        }
        let sourceRange: TimeRange
        do {
            sourceRange = try TimeRange(start: .zero, end: duration)
            let time = halfSecond(seconds)
            let updated = try project.insertingClip(
                assetID: assetID,
                sourceRange: sourceRange,
                at: time,
                in: sequenceID,
                track: trackID,
                id: id,
                sourceKind: assetKinds[assetID] ?? .video
            )
            let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
            project = updated
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            syncTimelineDuration()
            selectedClipID = id
            selectedTrackID = trackID
            succeed("已在 \(secondsText(time)) 插入素材。")
            rebuildPreview()
        } catch {
            fail("插入素材失败：\(error)")
        }
    }

    /// Adds working space to the right of the timeline so long stills/text and
    /// repeated trims have room without guessing a fixed cap.
    public func extendTimeline(by seconds: Double = 60) {
        timelineDuration = max(timelineDuration, 0) + max(seconds, 1)
    }
}
