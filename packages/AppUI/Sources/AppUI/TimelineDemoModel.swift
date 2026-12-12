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
    public internal(set) var sequenceID: SequenceID
    public internal(set) var videoTrackID: TrackID
    public internal(set) var audioTrackID: TrackID
    public let playback = PlaybackController()

    @Published public internal(set) var timelineDuration: Double = 24
    @Published public internal(set) var project: Project
    @Published public var operation: Operation = .insert
    @Published public var tool: CanvasTool = .select
    @Published public var editTime: Double = 2
    @Published public internal(set) var selectedTrackID: TrackID
    @Published public internal(set) var trackHeights: [TrackID: CGFloat]
    @Published public internal(set) var selectedClipID: ClipID?
    @Published public private(set) var statusMessage: String
    @Published public private(set) var statusIsError = false
    @Published public private(set) var canUndo = false
    @Published public private(set) var canRedo = false
    @Published public internal(set) var previewMessage: String? = "导入视频后在这里预览"
    @Published public internal(set) var isExporting = false
    @Published public internal(set) var exportProgress: Double = 0
    @Published public internal(set) var isPlaying = false
    @Published public var page: EditorPage = .edit
    @Published public var showsAssistant = false
    @Published public var showsHelp = false
    @Published public var inspectorTab: InspectorTab = .basic
    @Published public var hasSeenOnboarding = false
    @Published public var timelineZoom: Double = 18
    @Published public var timelineScroll: Double = 0
    @Published public var snappingEnabled = true
    @Published public internal(set) var isBrowsingProjects = true
    @Published public var projectURL: URL?
    @Published public internal(set) var recentProjects: [RecentProject] = []
    @Published public internal(set) var renderJobs: [RenderJob] = []
    @Published public internal(set) var currentRenderJobID: UUID?

    let insertionAssetID = AssetID()
    var assetURLs: [AssetID: URL] = [:]
    var assetDurations: [AssetID: RationalTime] = [:]
    var isImportedTimeline = false

    var exporter: SequenceExporter?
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
        self.selectedTrackID = videoTrackID
        self.trackHeights = [videoTrackID: 72, audioTrackID: 72]
        self.selectedClipID = Self.firstClipID(in: project, trackID: videoTrackID)
        self.statusMessage = "示例项目已载入。点击片段可选中，拖动画布上的编辑点。"
        self.hasSeenOnboarding = OnboardingStore.seen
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

    public var tracks: [Track] {
        project.sequences
            .first { $0.id == sequenceID }?
            .tracks ?? []
    }

    public var videoTracks: [Track] {
        tracks.filter { $0.kind == .video }
    }

    public var audioTracks: [Track] {
        tracks.filter { $0.kind == .audio }
    }

    public var allClips: [Clip] {
        tracks.flatMap(\.clips)
    }

    public var selectedTrack: Track? {
        tracks.first { $0.id == selectedTrackID } ?? tracks.first
    }

    public var selectedClip: Clip? {
        guard let selectedClipID else { return nil }
        return allClips.first { $0.id == selectedClipID }
    }

    public var projectSummary: String {
        let fps = Double(project.frameRate.num) / Double(project.frameRate.den)
        return String(
            format: "%d 视频轨 · %d 音频轨 · %d 片段 · %.0f fps",
            videoTracks.count,
            audioTracks.count,
            allClips.count,
            fps
        )
    }

    public var selectedClipDescription: String {
        guard let clip = selectedClip else { return "未选中片段" }
        let track = tracks.first { $0.clips.contains { $0.id == clip.id } }
        let label = track.map { TrackLabeling.label(for: $0, in: tracks) } ?? "?"
        let start = secondsText(clip.destRange.start)
        let end = secondsText(clip.destRange.end)
        return "\(label) · 时间轴 \(start)–\(end)"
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
        selectedTrackID = videoTrackID
        operation = .insert
        tool = .select
        editTime = 2
        timelineDuration = 24
        trackHeights = [videoTrackID: 72, audioTrackID: 72]
        statusMessage = "已重置示例项目。"
        statusIsError = false
        undoStack.removeAll()
        redoStack.removeAll()
        syncHistoryAvailability()
        assetURLs.removeAll()
        assetDurations.removeAll()
        isImportedTimeline = false
        previewMessage = "导入视频后在这里预览"
        isPlaying = false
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

    public func clips(in trackID: TrackID) -> [Clip] {
        project.sequences
            .first { $0.id == sequenceID }?
            .tracks
            .first { $0.id == trackID }?
            .clips ?? []
    }

    func containsClip(_ id: ClipID) -> Bool {
        allClips.contains { $0.id == id }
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
        case .invalidSplitPoint:
            "剃刀点必须落在片段内部（不能是边界）。"
        case .sourceRangeOutsideAsset:
            "滑移会超出素材范围，操作已取消。"
        case .markerNotFound:
            "找不到这个标记。"
        case .trackLocked:
            "这条轨道已锁定，先解锁再编辑。"
        case .trackNotEmpty:
            "轨道里还有片段，先清空再删除轨道。"
        default:
            generalMessage(for: error)
        }
    }

    private func generalMessage(for error: TimelineEditError) -> String {
        switch error {
        case .clipNotFound:
            "找不到选中的片段，请重新选择。"
        case .sequenceNotFound:
            "找不到演示序列。"
        case .trackNotFound:
            "找不到演示轨道。"
        case .emptyRange:
            "删除范围不能为空。"
        case let .invalidClip(modelError):
            "不变量阻止了操作：\(modelError)"
        case .arithmeticOverflow:
            "时间计算溢出，操作已取消。"
        default:
            "操作失败。"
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
