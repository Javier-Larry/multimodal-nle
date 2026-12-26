// swiftlint:disable function_body_length
import AutoEdit
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Detects silence in the selected clip's audio and ripples out those
    /// destination ranges across every track of the sequence. One undo step.
    public func removeSilenceFromSelectedClip() async {
        guard !isAnalyzing else { return }
        guard
            let clip = selectedClip,
            clip.sourceKind == .video,
            let url = assetURLs[clip.assetID]
        else {
            fail("先选中一个带音频的片段（视频或音频素材）。")
            return
        }
        let sequenceID = self.sequenceID
        isAnalyzing = true
        defer { isAnalyzing = false }
        let analysis: SilenceDetectionResult
        do {
            analysis = try await SilenceDetector.analyze(url: url)
        } catch {
            fail("静音检测失败：\(error)")
            return
        }
        let removed: [TimeRange]
        do {
            removed = try Self.removedRanges(for: clip, kept: analysis.kept)
        } catch {
            fail("静音区间映射失败。")
            return
        }
        guard !removed.isEmpty else {
            succeed("这个片段里没有检测到静音。")
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            project = try project.rippleDeletingRanges(removed, in: sequenceID)
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            syncTimelineDuration()
            if let selectedClipID, !containsClip(selectedClipID) {
                self.selectedClipID = nil
            }
            rebuildPreview()
            let removedSeconds = removed.reduce(0.0) {
                $0 + Double($1.duration.num) / Double($1.duration.den)
            }
            succeed(String(format: "已剪掉 %.2f 秒静音。", removedSeconds))
        } catch {
            fail("删除静音失败：\(error)")
        }
    }

    static func removedRanges(
        for clip: Clip,
        kept: [SilenceSpan]
    ) throws -> [TimeRange] {
        let sourceStart = Double(clip.sourceRange.start.num) / Double(clip.sourceRange.start.den)
        let sourceEnd = Double(clip.sourceRange.end.num) / Double(clip.sourceRange.end.den)
        let speed = Double(clip.speed.num) / Double(clip.speed.den)
        let durationSeconds = Double(clip.destRange.duration.num)
            / Double(clip.destRange.duration.den)
        let denominator: Int64 = 600
        var keptRanges: [TimeRange] = []
        for span in kept {
            let start = max(span.start, sourceStart)
            let end = min(span.end, sourceEnd)
            guard end > start else { continue }
            let localStart = (start - sourceStart) / speed
            let localEnd = (end - sourceStart) / speed
            let quantizedStart = Int64((min(max(localStart, 0), durationSeconds) * Double(denominator)).rounded())
            let quantizedEnd = Int64((min(max(localEnd, 0), durationSeconds) * Double(denominator)).rounded())
            guard quantizedEnd > quantizedStart,
                  let startOffset = try? RationalTime(num: quantizedStart, den: denominator),
                  let endOffset = try? RationalTime(num: quantizedEnd, den: denominator),
                  let rangeStart = try? clip.destRange.start + startOffset,
                  let rangeEnd = try? clip.destRange.start + endOffset,
                  let range = try? TimeRange(start: rangeStart, end: rangeEnd)
            else {
                continue
            }
            keptRanges.append(range)
        }
        keptRanges.sort { $0.start < $1.start }
        var merged: [TimeRange] = []
        for range in keptRanges {
            if let last = merged.last, range.start <= last.end {
                let end = max(last.end, range.end)
                if let combined = try? TimeRange(start: last.start, end: end) {
                    merged[merged.count - 1] = combined
                }
            } else {
                merged.append(range)
            }
        }
        var removed: [TimeRange] = []
        var cursor = clip.destRange.start
        for range in merged {
            if range.start > cursor, let gap = try? TimeRange(start: cursor, end: range.start) {
                removed.append(gap)
            }
            cursor = max(cursor, range.end)
        }
        if cursor < clip.destRange.end,
           let gap = try? TimeRange(start: cursor, end: clip.destRange.end) {
            removed.append(gap)
        }
        return removed.filter { !$0.isEmpty }
    }
}

// swiftlint:enable function_body_length
