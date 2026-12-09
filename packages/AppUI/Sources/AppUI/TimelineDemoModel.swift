import AVFoundation
import Combine
import Foundation
import RenderPipeline
import TimelineCore

/// Drives the visible timeline demo with a small in-memory sample project.
///
/// Every button press calls an L1 edit operation; the demo never mutates the
/// project directly, so the on-screen result is the real edit semantics.
@MainActor
public final class TimelineDemoModel: ObservableObject {
    public let sequenceID: SequenceID
    public let videoTrackID: TrackID
    public let audioTrackID: TrackID
    public let playback = PlaybackController()

    @Published public internal(set) var timelineDuration: Double = 24
    @Published public internal(set) var project: Project
    @Published public var operation: Operation = .insert
    @Published public var tool: CanvasTool = .select
    @Published public var editTime: Double = 2
    @Published public internal(set) var videoTrackHeight: CGFloat = 72
    @Published public internal(set) var audioTrackHeight: CGFloat = 72
    @Published public internal(set) var selectedClipID: ClipID?
    @Published public private(set) var statusMessage: String
    @Published public private(set) var statusIsError = false
    @Published public private(set) var canUndo = false
    @Published public private(set) var canRedo = false
    @Published public internal(set) var previewMessage: String? = "导入视频后在这里预览"

    let insertionAssetID = AssetID()
    var assetURLs: [AssetID: URL] = [:]
    var assetDurations: [AssetID: RationalTime] = [:]
    var isImportedTimeline = false

    var undoStack: [Snapshot] = []
    var redoStack: [Snapshot] = []

    public init() {
        let sequenceID = SequenceID()
        let videoTrackID = TrackID()
        let audioTrackID = TrackID()
        self.sequenceID = sequenceID
        self.videoTrackID = videoTrackID
        self.audioTrackID = audioTrackID

        let project = TimelineDemoSample.make(
            sequenceID: sequenceID,
            videoTrackID: videoTrackID,
            audioTrackID: audioTrackID
        )
        self.project = project
        self.selectedClipID = Self.firstClipID(in: project, trackID: videoTrackID)
        self.statusMessage = "示例项目已载入。点击片段可选中，拖动画布上的编辑点。"
    }

    public var maxEditTime: Double {
        max(timelineDuration - 2, 0)
    }

    public var videoClips: [Clip] {
        clips(in: videoTrackID)
    }

    public var audioClips: [Clip] {
        clips(in: audioTrackID)
    }

    public var selectedClip: Clip? {
        guard let selectedClipID else { return nil }
        return (videoClips + audioClips).first { $0.id == selectedClipID }
    }

    public var projectSummary: String {
        let fps = Double(project.frameRate.num) / Double(project.frameRate.den)
        return String(
            format: "%d 视频 · %d 音频 · %.0f fps",
            videoClips.count,
            audioClips.count,
            fps
        )
    }

    public var selectedClipDescription: String {
        guard let clip = selectedClip else { return "未选中片段" }
        let track = videoClips.contains { $0.id == clip.id } ? "V1" : "A1"
        let start = secondsText(clip.destRange.start)
        let end = secondsText(clip.destRange.end)
        return "\(track) · 时间轴 \(start)–\(end)"
    }

    public func selectClip(_ id: ClipID) {
        guard containsClip(id) else { return }
        selectedClipID = id
    }

    /// Canvas drags report screen positions; clamp before they reach the
    /// timeline so a stray drag cannot leave the demo timeline.
    public func setEditTime(_ seconds: Double) {
        editTime = min(max(seconds, 0), maxEditTime)
        if isImportedTimeline {
            seekPreview()
        }
    }

    public func reset() {
        project = TimelineDemoSample.make(
            sequenceID: sequenceID,
            videoTrackID: videoTrackID,
            audioTrackID: audioTrackID
        )
        selectedClipID = Self.firstClipID(in: project, trackID: videoTrackID)
        operation = .insert
        tool = .select
        editTime = 2
        timelineDuration = 24
        videoTrackHeight = 72
        audioTrackHeight = 72
        statusMessage = "已重置示例项目。"
        statusIsError = false
        undoStack.removeAll()
        redoStack.removeAll()
        syncHistoryAvailability()
        assetURLs.removeAll()
        assetDurations.removeAll()
        isImportedTimeline = false
        previewMessage = "导入视频后在这里预览"
        playback.stop()
    }

    public func apply() {
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            guard try perform() else { return }
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            syncTimelineDuration()
            rebuildPreview()
        } catch let error as TimelineEditError {
            fail(message(for: error))
        } catch {
            fail("操作失败：\(error)")
        }
    }

    public func undo() {
        guard let snapshot = undoStack.popLast() else { return }
        redoStack.append(Snapshot(project: project, selectedClipID: selectedClipID))
        restore(snapshot, message: "已撤销上一步操作。")
    }

    public func redo() {
        guard let snapshot = redoStack.popLast() else { return }
        undoStack.append(Snapshot(project: project, selectedClipID: selectedClipID))
        restore(snapshot, message: "已重做上一步操作。")
    }

    private func restore(_ snapshot: Snapshot, message: String) {
        project = snapshot.project
        selectedClipID = snapshot.selectedClipID
        statusMessage = "\(message) 当前视频轨 \(videoClips.count) 个片段。"
        statusIsError = false
        syncHistoryAvailability()
        syncTimelineDuration()
        rebuildPreview()
    }

    func syncHistoryAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    /// Importing media is not an L1 edit, so it resets the undo history.
    func clearHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
        syncHistoryAvailability()
    }

    // MARK: - Helpers

    func clips(in trackID: TrackID) -> [Clip] {
        project.sequences
            .first { $0.id == sequenceID }?
            .tracks
            .first { $0.id == trackID }?
            .clips ?? []
    }

    func containsClip(_ id: ClipID) -> Bool {
        (videoClips + audioClips).contains { $0.id == id }
    }

    func succeed(_ message: String) {
        statusMessage = "\(message) 当前视频轨 \(videoClips.count) 个片段。"
        statusIsError = false
    }

    func fail(_ message: String) {
        statusMessage = message
        statusIsError = true
    }

    func message(for error: TimelineEditError) -> String {
        switch error {
        case .clipNotFound:
            "找不到选中的片段，请重新选择。"
        case .sequenceNotFound:
            "找不到演示序列。"
        case .trackNotFound:
            "找不到演示轨道。"
        case .emptyRange:
            "删除范围不能为空。"
        case .invalidSplitPoint:
            "剃刀点必须落在片段内部（不能是边界）。"
        case .sourceRangeOutsideAsset:
            "滑移会超出素材范围，操作已取消。"
        case .markerNotFound:
            "找不到这个标记。"
        case let .invalidClip(modelError):
            "不变量阻止了操作：\(modelError)"
        case .arithmeticOverflow:
            "时间计算溢出，操作已取消。"
        }
    }

    func secondsText(_ time: RationalTime) -> String {
        String(format: "%.1fs", Double(time.num) / Double(time.den))
    }

    private static func firstClipID(in project: Project, trackID: TrackID) -> ClipID? {
        project.sequences
            .first?
            .tracks
            .first { $0.id == trackID }?
            .clips
            .first?
            .id
    }
}

struct Snapshot {
    let project: Project
    let selectedClipID: ClipID?
}
