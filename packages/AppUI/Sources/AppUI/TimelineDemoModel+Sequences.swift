import Foundation
import RenderPipeline
import TimelineCore

/// A sequence shown in the media pool's sequence section.
public struct SequenceInfo: Identifiable, Sendable, Equatable {
    public let id: SequenceID
    public let name: String
    public let duration: RationalTime
    public let clipCount: Int
    public let isCurrent: Bool
    public let isReferenced: Bool

    public var durationText: String {
        let seconds = Double(duration.num) / Double(duration.den)
        return String(format: "%.1fs", seconds)
    }
}

/// Parent state captured when diving into a nested sequence.
struct SequenceNavigationState {
    let sequenceID: SequenceID
    let videoTrackID: TrackID
    let audioTrackID: TrackID
    let selectedTrackID: TrackID
    let selectedClipID: ClipID?
    let editTime: Double
}

extension TimelineDemoModel {
    public var currentSequenceName: String {
        project.sequences.first { $0.id == sequenceID }?.name ?? "序列"
    }

    /// Every sequence in the project, with the current one flagged so the
    /// media pool can highlight it instead of hiding it.
    public var sequenceInfos: [SequenceInfo] {
        let referenced = Set(
            project.sequences
                .flatMap(\.tracks)
                .flatMap(\.clips)
                .compactMap(\.nestedSequenceID)
        )
        return project.sequences.map { sequence in
            SequenceInfo(
                id: sequence.id,
                name: sequence.name,
                duration: sequence.duration,
                clipCount: sequence.tracks.reduce(0) { $0 + $1.clips.count },
                isCurrent: sequence.id == sequenceID,
                isReferenced: referenced.contains(sequence.id)
            )
        }
    }

    /// Root-to-current path for the timeline breadcrumb.
    public var navigationPath: [(id: SequenceID, name: String)] {
        (sequenceStack.map(\.sequenceID) + [sequenceID]).compactMap { id in
            project.sequences
                .first { $0.id == id }
                .map { (id, $0.name) }
        }
    }

    public var isInsideNestedSequence: Bool {
        !sequenceStack.isEmpty
    }

    var sequenceNameMap: [SequenceID: String] {
        Dictionary(
            uniqueKeysWithValues: project.sequences.map { ($0.id, $0.name) }
        )
    }

    /// One plan for preview, export, color analysis, and scopes so nested
    /// sequences render the same everywhere.
    func compositionPlan() throws -> CompositionPlan {
        guard let sequence = currentSequence else {
            throw RenderPipelineError.emptyTimeline
        }
        return try CompositionPlan.make(sequence: sequence, in: project)
    }

    // MARK: - Navigation

    /// Opens a sequence and remembers the current one so "返回" lands where the
    /// user came from.
    public func enterSequence(_ id: SequenceID) {
        guard id != sequenceID else { return }
        guard let target = project.sequences.first(where: { $0.id == id }) else {
            fail("找不到这个序列。")
            return
        }
        guard sequenceStack.count < Project.maxNestingDepth else {
            fail("嵌套层级太深，先返回上层再打开。")
            return
        }
        sequenceStack.append(navigationState())
        activate(target)
        succeed("已进入序列「\(target.name)」。")
    }

    @discardableResult
    public func returnToParentSequence() -> Bool {
        guard let state = sequenceStack.popLast() else {
            fail("已经在主序列了。")
            return false
        }
        restoreNavigation(state)
        return true
    }

    /// Breadcrumb jumps: keep the stack above `id` and drop the rest.
    public func returnToSequence(_ id: SequenceID) {
        guard id != sequenceID else { return }
        guard
            let index = sequenceStack.lastIndex(where: { $0.sequenceID == id })
        else {
            enterSequence(id)
            return
        }
        let state = sequenceStack[index]
        sequenceStack.removeSubrange(index...)
        restoreNavigation(state)
    }

    public func openNestedClip(_ clipID: ClipID) {
        guard
            let clip = allClips.first(where: { $0.id == clipID }),
            clip.sourceKind == .sequence,
            let childID = clip.nestedSequenceID
        else {
            fail("这个片段不是嵌套序列。")
            return
        }
        enterSequence(childID)
    }

    // MARK: - Sequence creation and placement

    @discardableResult
    public func createSequence(name: String? = nil) -> SequenceID? {
        let title = name ?? "序列 \(project.sequences.count + 1)"
        do {
            let sequence = try Sequence(
                name: title,
                tracks: [
                    try Track(kind: .video, name: "V1"),
                    try Track(kind: .audio, name: "A1")
                ]
            )
            let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
            project = try project.addingSequence(sequence)
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            enterSequence(sequence.id)
            succeed("已新建序列「\(title)」，导入素材即可开始剪辑。")
            return sequence.id
        } catch let error as TimelineEditError {
            fail(message(for: error))
            return nil
        } catch {
            fail("新建序列失败：\(error)")
            return nil
        }
    }

    /// Places a child sequence on the current timeline as a nested clip.
    public func insertNestedSequence(
        _ childID: SequenceID,
        at seconds: Double,
        trackID: TrackID
    ) {
        guard let child = project.sequences.first(where: { $0.id == childID }) else {
            fail("找不到这个序列。")
            return
        }
        guard child.id != sequenceID else {
            fail("不能把序列插入它自己。")
            return
        }
        guard child.duration > .zero else {
            fail("这个序列还没有片段，先打开它做点内容。")
            return
        }
        guard tracks.contains(where: { $0.id == trackID && $0.kind == .video }) else {
            fail("嵌套序列只能放到视频轨。")
            return
        }
        guard !sequenceReaches(from: childID, target: sequenceID) else {
            fail("会形成循环嵌套，操作已取消。")
            return
        }

        do {
            let sourceRange = try TimeRange(start: .zero, end: child.duration)
            let start = halfSecond(seconds)
            let clipID = ClipID()
            let inserted = commit(
                { [sequenceID] project in
                    try project.insertingClip(
                        assetID: AssetID(),
                        sourceRange: sourceRange,
                        at: start,
                        in: sequenceID,
                        track: trackID,
                        id: clipID,
                        sourceKind: .sequence,
                        nestedSequenceID: childID
                    )
                },
                success: "已插入序列「\(child.name)」（\(secondsText(child.duration))）。"
            )
            guard inserted else { return }
            selectedClipID = clipID
            selectedTrackID = trackID
            inspectorTab = .basic
        } catch {
            fail("插入序列失败：\(error)")
        }
    }

    /// Timeline-toolbar entry point: drops the sequence at the playhead on the
    /// selected video track, or the first video track when none is selected.
    public func insertNestedSequenceAtPlayhead(_ childID: SequenceID) {
        let target = selectedTrack?.kind == .video
            ? selectedTrack
            : videoTracks.first
        guard let target else {
            fail("先添加一条视频轨。")
            return
        }
        insertNestedSequence(childID, at: editTime, trackID: target.id)
    }

    // MARK: - Helpers

    private func navigationState() -> SequenceNavigationState {
        SequenceNavigationState(
            sequenceID: sequenceID,
            videoTrackID: videoTrackID,
            audioTrackID: audioTrackID,
            selectedTrackID: selectedTrackID,
            selectedClipID: selectedClipID,
            editTime: editTime
        )
    }

    func activate(_ sequence: Sequence) {
        sequenceID = sequence.id
        videoTrackID = sequence.tracks.first { $0.kind == .video }?.id ?? TrackID()
        audioTrackID = sequence.tracks.first { $0.kind == .audio }?.id ?? TrackID()
        selectedTrackID = sequence.tracks.first?.id ?? videoTrackID
        selectedClipID = sequence.tracks.flatMap(\.clips).first?.id
        for track in sequence.tracks where trackHeights[track.id] == nil {
            trackHeights[track.id] = 76
        }
        editTime = 0
        isPlaying = false
        playback.stop()
        syncTimelineDuration()
        rebuildPreview()
    }

    private func restoreNavigation(_ state: SequenceNavigationState) {
        guard let sequence = project.sequences.first(where: { $0.id == state.sequenceID }) else {
            fail("这个序列已经不存在了。")
            sequenceStack.removeAll()
            if let root = project.rootSequenceID ?? project.sequences.first?.id,
               let rootSequence = project.sequences.first(where: { $0.id == root }) {
                activate(rootSequence)
            }
            return
        }
        sequenceID = sequence.id
        videoTrackID = state.videoTrackID
        audioTrackID = state.audioTrackID
        selectedTrackID = state.selectedTrackID
        selectedClipID = state.selectedClipID.flatMap { id in
            sequence.tracks.flatMap(\.clips).first { $0.id == id }?.id
        }
        editTime = state.editTime
        isPlaying = false
        playback.stop()
        syncTimelineDuration()
        editTime = min(editTime, maxEditTime)
        rebuildPreview()
        succeed("已返回序列「\(sequence.name)」。")
    }

    /// Cycle pre-check. Project init also rejects cycles; this exists to give
    /// the user a sentence instead of an invariant error.
    private func sequenceReaches(from start: SequenceID, target: SequenceID) -> Bool {
        var visited = Set<SequenceID>()
        var queue = [start]
        while let next = queue.popLast() {
            if next == target { return true }
            guard visited.insert(next).inserted else { continue }
            guard let sequence = project.sequences.first(where: { $0.id == next }) else {
                continue
            }
            queue += sequence.tracks
                .flatMap(\.clips)
                .compactMap(\.nestedSequenceID)
        }
        return false
    }
}
