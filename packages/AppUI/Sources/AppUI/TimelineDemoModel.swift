import AutoEdit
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
    static let seedAssistantGreeting =
        "把素材导入媒体池，然后告诉我要做什么。首次使用请先在右上角设置里验证并连接 DeepSeek。"

    public internal(set) var sequenceID: SequenceID
    public internal(set) var videoTrackID: TrackID
    public internal(set) var audioTrackID: TrackID
    public let playback = PlaybackController()

    @Published public internal(set) var timelineDuration: Double = 24
    @Published public internal(set) var project: Project
    /// Delivery dimensions for the current project; nil means use the export
    /// preset's native size. Persisted with the project document.
    @Published public var renderWidth: Int?
    @Published public var renderHeight: Int?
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
    @Published public internal(set) var isPlaying = false {
        didSet {
            isPlaying ? startPlayheadSync() : stopPlayheadSync()
        }
    }
    @Published public internal(set) var timelineVisibleSeconds: Double = 12
    @Published public internal(set) var isAnalyzing = false
    @Published public internal(set) var clipLoudness: LoudnessReport?
    @Published public internal(set) var loudnessClipID: ClipID?
    @Published public internal(set) var isMeasuringLoudness = false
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
    @Published public internal(set) var missingAssetRefs: [AssetReference] = []
    @Published public internal(set) var isTimeEffectProcessing = false
    @Published public internal(set) var autosavedAt: Date?
    @Published public internal(set) var agentStreamingText = ""
    @Published public internal(set) var agentStage: String?
    @Published public internal(set) var agentError: String?
    @Published public var agentAllowNetwork = false
    @Published public internal(set) var agentQuestion: AgentQuestion?
    @Published public internal(set) var agentApproval: AgentApproval?
    @Published public internal(set) var agentOutcome: AgentOutcome?
    @Published public internal(set) var agentToolEvents: [AgentToolEvent] = []
    @Published public internal(set) var agentRunHistory: [AgentRunRecord] = []
    @Published public internal(set) var assistantMessages: [AssistantChatMessage] = [
        AssistantChatMessage(
            role: .assistant,
            text: TimelineDemoModel.seedAssistantGreeting
        )
    ]

    /// Parent sequences captured when diving into a nested clip. The last
    /// entry is the direct parent; empty means the root timeline.
    internal(set) var sequenceStack: [SequenceNavigationState] = []

    let insertionAssetID = AssetID()
    var assetURLs: [AssetID: URL] = [:]
    var assetDurations: [AssetID: RationalTime] = [:]
    var assetKinds: [AssetID: ClipSourceKind] = [:]
    var musicAssets: [AssetID: URL] = [:]
    var musicDurations: [AssetID: RationalTime] = [:]
    var isImportedTimeline = false

    var exporter: SequenceExporter?
    var agentRunTask: Task<Void, Never>?
    /// The detached task that owns the Swarm loop. Cancelling the wrapper does
    /// not propagate into a detached child, so stop must cancel this handle too.
    var agentWorkTask: Task<SwarmAgentOutcome, Error>?
    var agentRunID: UUID?
    var agentRuntime: SwarmEditAgent?
    var agentRuntimeFactory: (() -> SwarmEditAgent)?
    var agentRunHistoryStore = AgentRunHistoryStore()
    var agentAnswerContinuation: CheckedContinuation<String?, Never>?
    var agentApprovalContinuation: CheckedContinuation<Bool, Never>?
    var playheadTimer: Timer?
    var autosaveTimer: Timer?
    var autosaveStore = AutosaveStore()
    var renderJobStore = RenderJobStore()
    var lastAutosavedProject: Project?
    var lastAutosavedAssetURLs: [AssetID: URL] = [:]
    var undoStack: [Snapshot] = []
    var redoStack: [Snapshot] = []
    /// Timeline version used by the DeepSeek Harness tool bridge. It starts at
    /// 1 for a fresh project and advances once per successful mutating tool.
    var bridgeTimelineVersion = 1
    /// Enabled by the app's autosave lifecycle; unit tests opt in explicitly
    /// so bridge tests never touch the user's real recovery file.
    var persistBridgeEdits = false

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
        self.renderJobs = renderJobStore.load()
        self.agentRunHistory = agentRunHistoryStore.load()
    }

    public func reset() {
        project = TimelineDemoSample.make(
            sequenceID: sequenceID,
            videoTrackID: videoTrackID,
            audioTrackID: audioTrackID
        )
        renderWidth = nil
        renderHeight = nil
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
        assetKinds.removeAll()
        sequenceStack.removeAll()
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
        // Creating a sequence and then undoing removes it; never leave the
        // editor pointing at a sequence the project no longer contains.
        if !project.sequences.contains(where: { $0.id == sequenceID }) {
            sequenceStack.removeAll()
            if let rootID = project.rootSequenceID,
               let root = project.sequences.first(where: { $0.id == rootID }) {
                activate(root)
            }
        }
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

    private static func firstClipID(in project: Project, trackID: TrackID) -> ClipID? {
        project.sequences
            .first?
            .tracks
            .first { $0.id == trackID }?
            .clips
            .first?
            .id
    }

    func succeed(_ message: String) {
        statusMessage = "\(message) 当前视频轨 \(videoClips.count) 个片段。"
        statusIsError = false
    }

    func fail(_ message: String) {
        statusMessage = message
        statusIsError = true
    }
}

struct Snapshot {
    let project: Project
    let selectedClipID: ClipID?
}
