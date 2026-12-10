import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Applies an M5 clip edit through the same snapshot/undo path as every
    /// other operation. The future inspector calls these methods directly.
    public func setSelectedClipSpeed(_ speed: ClipSpeed) {
        applyMotionEdit(message: "已修改选中片段的速度。") { project, clipID in
            try project.settingClipSpeed(clipID, to: speed)
        }
    }

    public func setSelectedClipAnimation(_ animation: ClipAnimation?) {
        applyMotionEdit(message: "已修改选中片段的关键帧。") { project, clipID in
            try project.settingClipAnimation(clipID, animation: animation)
        }
    }

    public func setSelectedClipAudio(_ audio: ClipAudioSettings) {
        applyMotionEdit(message: "已修改选中片段的音频。") { project, clipID in
            try project.settingClipAudio(clipID, audio: audio)
        }
    }

    private func applyMotionEdit(
        message: String,
        _ edit: (Project, ClipID) throws -> Project
    ) {
        guard let clipID = selectedClipID, containsClip(clipID) else {
            fail("先在时间轴上点一个片段，再修改它。")
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            project = try edit(project, clipID)
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            syncTimelineDuration()
            rebuildPreview()
            succeed(message)
        } catch let error as TimelineEditError {
            fail(self.message(for: error))
        } catch {
            fail("操作失败：\(error)")
        }
    }
}
