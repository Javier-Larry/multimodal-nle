import AppKit
import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Imports a still image as a 3-second clip. The file is referenced
    /// directly; L2 composites it as a static layer, so it can be extended to
    /// any duration without generating a video file.
    public func importImage(from url: URL) {
        guard StillAssetSupport.isImage(url) else {
            fail("这个文件不是图片。")
            return
        }
        let assetID = AssetID()
        guard
            let duration = try? RationalTime(num: 3, den: 1),
            let range = try? TimeRange(start: .zero, end: duration)
        else {
            fail("无法创建图片片段。")
            return
        }
        assetURLs[assetID] = url
        assetDurations[assetID] = duration
        assetKinds[assetID] = .image
        insertStillClip(
            assetID: assetID,
            sourceKind: .image,
            text: nil,
            duration: duration,
            sourceRange: range
        )
        succeed("已导入图片 \(url.lastPathComponent)（默认 3 秒）。")
    }

    public func addTextClip(_ text: ClipText) {
        guard
            let duration = try? RationalTime(num: 3, den: 1),
            let range = try? TimeRange(start: .zero, end: duration)
        else {
            fail("无法创建文字片段。")
            return
        }
        insertStillClip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            duration: duration,
            sourceRange: range
        )
        succeed("已添加文字片段。")
    }

    public func addSticker(from url: URL) {
        importImage(from: url)
    }

    public func updateSelectedText(_ text: ClipText) {
        guard let clipID = selectedClipID else {
            fail("先选中一个文字片段。")
            return
        }
        do {
            let updated = try project.settingClipText(clipID, text: text)
            let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
            project = updated
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            rebuildPreview()
            succeed("已更新文字。")
        } catch {
            fail("更新文字失败：\(error)")
        }
    }

    private func insertStillClip(
        assetID: AssetID,
        sourceKind: ClipSourceKind,
        text: ClipText?,
        duration: RationalTime,
        sourceRange: TimeRange
    ) {
        let clipID = ClipID()
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            if !isImportedTimeline {
                try installFirstStill(
                    assetID: assetID,
                    sourceKind: sourceKind,
                    text: text,
                    sourceRange: sourceRange,
                    clipID: clipID
                )
            } else {
                guard try appendStill(
                    assetID: assetID,
                    sourceKind: sourceKind,
                    text: text,
                    sourceRange: sourceRange,
                    clipID: clipID
                ) else {
                    return
                }
            }
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            selectedClipID = clipID
            selectedTrackID = videoTrackID
            trackHeights[videoTrackID] = trackHeights[videoTrackID] ?? 76
            syncTimelineDuration()
            inspectorTab = sourceKind == .text ? .text : .basic
            rebuildPreview()
        } catch {
            fail("添加片段失败：\(error)")
        }
    }

    private func installFirstStill(
        assetID: AssetID,
        sourceKind: ClipSourceKind,
        text: ClipText?,
        sourceRange: TimeRange,
        clipID: ClipID
    ) throws {
        let clip = try Clip(
            id: clipID,
            assetID: assetID,
            sourceKind: sourceKind,
            text: text,
            sourceRange: sourceRange,
            destRange: sourceRange
        )
        let track = try Track(
            id: videoTrackID,
            kind: .video,
            clips: [clip]
        )
        let sequence = try Sequence(
            id: sequenceID,
            name: "Still Sequence",
            tracks: [track]
        )
        project = try Project(
            schemaVersion: project.schemaVersion,
            frameRate: project.frameRate,
            sequences: [sequence]
        )
        isImportedTimeline = true
    }

    private func appendStill(
        assetID: AssetID,
        sourceKind: ClipSourceKind,
        text: ClipText?,
        sourceRange: TimeRange,
        clipID: ClipID
    ) throws -> Bool {
        guard let trackID = targetVideoTrackID else {
            fail("先添加一条视频轨。")
            return false
        }
        project = try project.insertingClip(
            assetID: assetID,
            sourceRange: sourceRange,
            at: halfSecond(editTime),
            in: sequenceID,
            track: trackID,
            id: clipID,
            sourceKind: sourceKind,
            text: text
        )
        return true
    }
}
