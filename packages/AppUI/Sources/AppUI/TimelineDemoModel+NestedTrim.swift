import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Nested clips can only be trimmed inside the child sequence's content:
    /// the placement window never asks for frames the child does not have.
    func applyNestedTrim(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        context: TimelineDemoModel.StillTrimContext
    ) {
        let targetSeconds = Double(target.num) / Double(target.den)
        if targetSeconds > timelineDuration - 3 {
            timelineDuration = targetSeconds + 60
        }
        do {
            let ranges = try nestedRanges(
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
                success: edge == .leading ? "已修剪嵌套序列入点。" : "已修剪嵌套序列出点。"
            )
        } catch let error as TimelineEditError {
            fail(message(for: error))
        } catch {
            fail("修剪失败：\(error)")
        }
    }

    func nestedRanges(
        _ clip: Clip,
        edge: TrimEdge,
        target: RationalTime,
        context: TimelineDemoModel.StillTrimContext
    ) throws -> (source: TimeRange, destination: TimeRange) {
        guard
            let childID = clip.nestedSequenceID,
            let child = project.sequences.first(where: { $0.id == childID })
        else {
            throw TimelineEditError.sequenceNotFound(clip.nestedSequenceID ?? SequenceID())
        }
        let previous = previousEnd(track: context.track, index: context.index)
        let next = context.index + 1 < context.track.clips.count
            ? context.track.clips[context.index + 1].destRange.start
            : try context.timelineEnd + RationalTime(num: 3600, den: 1)
        switch edge {
        case .leading:
            let destEnd = clip.destRange.end
            let earliest = try clip.destRange.start - clip.sourceRange.start
            let lower = max(previous, earliest)
            let start = max(min(target, try destEnd - context.frame), lower)
            let offset = try start - clip.destRange.start
            let sourceStart = try clip.sourceRange.start + offset
            return (
                try TimeRange(start: sourceStart, end: clip.sourceRange.end),
                try TimeRange(start: start, end: destEnd)
            )
        case .trailing:
            let destStart = clip.destRange.start
            let handle = try child.duration - clip.sourceRange.end
            let latest = try clip.destRange.end + handle
            let upper = min(next, latest)
            let end = min(max(target, try destStart + context.frame), upper)
            let added = try end - clip.destRange.end
            let sourceEnd = try clip.sourceRange.end + added
            return (
                try TimeRange(start: clip.sourceRange.start, end: sourceEnd),
                try TimeRange(start: destStart, end: end)
            )
        }
    }

}
