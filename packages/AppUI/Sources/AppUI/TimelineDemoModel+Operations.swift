import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Applies the selected operation. Returns `false` when the operation
    /// refused early without changing the timeline, so it does not pollute the
    /// undo history.
    func perform() throws -> Bool {
        // The canvas snaps to half seconds; keep that exactness instead of
        // rounding again, so what the user sees is what L1 executes.
        let halfSeconds = Int64((editTime * 2).rounded())
        let start = try RationalTime(num: halfSeconds, den: 2)
        let twoSeconds = try RationalTime(num: 2, den: 1)

        switch operation {
        case .insert, .overwrite, .ripple:
            guard let trackID = targetVideoTrackID else {
                fail("先添加一条视频轨，再执行这个操作。")
                return false
            }
            switch operation {
            case .insert:
                try performInsert(at: start, maxDuration: twoSeconds, trackID: trackID)
            case .overwrite:
                try performOverwrite(at: start, maxDuration: twoSeconds, trackID: trackID)
            default:
                try performRipple(at: start, duration: twoSeconds, trackID: trackID)
            }
        case .trim:
            return try performTrim()
        }
        return true
    }

    private func performInsert(
        at start: RationalTime,
        maxDuration: RationalTime,
        trackID: TrackID
    ) throws {
        let (assetID, sourceRange) = try editingSource(maxDuration: maxDuration)
        let newID = ClipID()
        project = try project.insertingClip(
            assetID: assetID,
            sourceRange: sourceRange,
            at: start,
            in: sequenceID,
            track: trackID,
            id: newID
        )
        selectedClipID = newID
        succeed("已插入片段；后面的片段右移。")
    }

    private func performOverwrite(
        at start: RationalTime,
        maxDuration: RationalTime,
        trackID: TrackID
    ) throws {
        let (assetID, sourceRange) = try editingSource(maxDuration: maxDuration)
        let destRange = try TimeRange(start: start, end: start + sourceRange.duration)
        let newID = ClipID()
        project = try project.overwritingClip(
            assetID: assetID,
            sourceRange: sourceRange,
            destRange: destRange,
            in: sequenceID,
            track: trackID,
            id: newID
        )
        selectedClipID = newID
        succeed("已覆盖；被切到的片段已修剪或切开。")
    }

    private func performRipple(
        at start: RationalTime,
        duration: RationalTime,
        trackID: TrackID
    ) throws {
        let range = try TimeRange(start: start, end: start + duration)
        project = try project.rippleDeletingRange(
            range,
            in: sequenceID,
            track: trackID
        )
        if let selectedClipID, !containsClip(selectedClipID) {
            self.selectedClipID = allClips.first?.id
        }
        succeed("已删除片段并合拢空隙。")
    }

    private func performTrim() throws -> Bool {
        guard let clipID = selectedClipID, let clip = selectedClip else {
            fail("先在时间轴上点一个片段，再修剪。")
            return false
        }
        let oneSecond = try RationalTime(num: 1, den: 1)
        let newDuration = try clip.destRange.duration - oneSecond
        guard newDuration > .zero else {
            fail("这个片段已经不能再缩短了。")
            return false
        }
        let newSource = try TimeRange(
            start: clip.sourceRange.start,
            end: clip.sourceRange.start + newDuration
        )
        let newDest = try TimeRange(
            start: clip.destRange.start,
            end: clip.destRange.start + newDuration
        )
        project = try project.trimmingClip(
            clipID,
            sourceRange: newSource,
            destRange: newDest
        )
        succeed("已把选中片段缩短 1 秒。")
        return true
    }

    /// Insert and overwrite take material from a real imported asset when one
    /// is available; without media they keep the demo's synthetic clip.
    private func editingSource(maxDuration: RationalTime) throws -> (AssetID, TimeRange) {
        let clipToCopy: Clip? = {
            if let selectedClip, isResolvable(selectedClip.assetID) {
                return selectedClip
            }
            return allClips.first { isResolvable($0.assetID) }
        }()

        guard let clipToCopy else {
            return (insertionAssetID, try TimeRange(start: .zero, end: maxDuration))
        }

        let available = assetDurations[clipToCopy.assetID] ?? maxDuration
        let duration = available < maxDuration ? available : maxDuration
        guard duration > .zero else {
            return (clipToCopy.assetID, try TimeRange(start: .zero, end: maxDuration))
        }
        return (clipToCopy.assetID, try TimeRange(start: .zero, end: duration))
    }

    private func isResolvable(_ assetID: AssetID) -> Bool {
        assetURLs[assetID] != nil
    }
}
