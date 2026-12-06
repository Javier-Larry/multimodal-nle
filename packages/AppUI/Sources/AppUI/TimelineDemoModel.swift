import Combine
import Foundation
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
    public let timelineDuration: Double = 24

    @Published public private(set) var project: Project
    @Published public var operation: Operation = .insert
    @Published public var editTime: Double = 2
    @Published public private(set) var selectedClipID: ClipID?
    @Published public private(set) var statusMessage: String
    @Published public private(set) var statusIsError = false

    private let insertionAssetID = AssetID()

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
        timelineDuration - 2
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
        "\(videoClips.count) 视频 · \(audioClips.count) 音频 · 30 fps"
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
    }

    public func reset() {
        project = TimelineDemoSample.make(
            sequenceID: sequenceID,
            videoTrackID: videoTrackID,
            audioTrackID: audioTrackID
        )
        selectedClipID = Self.firstClipID(in: project, trackID: videoTrackID)
        operation = .insert
        editTime = 2
        statusMessage = "已重置示例项目。"
        statusIsError = false
    }

    public func apply() {
        do {
            try perform()
        } catch let error as TimelineEditError {
            fail(message(for: error))
        } catch {
            fail("操作失败：\(error)")
        }
    }

    // MARK: - Operations

    private func perform() throws {
        // The canvas snaps to half seconds; keep that exactness instead of
        // rounding again, so what the user sees is what L1 executes.
        let halfSeconds = Int64((editTime * 2).rounded())
        let start = try RationalTime(num: halfSeconds, den: 2)
        let twoSeconds = try RationalTime(num: 2, den: 1)
        let sourceRange = try TimeRange(start: .zero, end: twoSeconds)

        switch operation {
        case .insert:
            try performInsert(at: start, sourceRange: sourceRange)
        case .overwrite:
            try performOverwrite(at: start, sourceRange: sourceRange)
        case .ripple:
            try performRipple(at: start)
        case .trim:
            try performTrim()
        }
    }

    private func performInsert(at start: RationalTime, sourceRange: TimeRange) throws {
        let newID = ClipID()
        project = try project.insertingClip(
            assetID: insertionAssetID,
            sourceRange: sourceRange,
            at: start,
            in: sequenceID,
            track: videoTrackID,
            id: newID
        )
        selectedClipID = newID
        succeed("已插入 2 秒片段；后面的片段右移。")
    }

    private func performOverwrite(at start: RationalTime, sourceRange: TimeRange) throws {
        let twoSeconds = try RationalTime(num: 2, den: 1)
        let destRange = try TimeRange(start: start, end: start + twoSeconds)
        let newID = ClipID()
        project = try project.overwritingClip(
            assetID: insertionAssetID,
            sourceRange: sourceRange,
            destRange: destRange,
            in: sequenceID,
            track: videoTrackID,
            id: newID
        )
        selectedClipID = newID
        succeed("已覆盖 2 秒；被切到的片段已修剪或切开。")
    }

    private func performRipple(at start: RationalTime) throws {
        let twoSeconds = try RationalTime(num: 2, den: 1)
        let range = try TimeRange(start: start, end: start + twoSeconds)
        project = try project.rippleDeletingRange(
            range,
            in: sequenceID,
            track: videoTrackID
        )
        if let selectedClipID, !containsClip(selectedClipID) {
            self.selectedClipID = videoClips.first?.id
        }
        succeed("已删除 2 秒并合拢空隙。")
    }

    private func performTrim() throws {
        guard let clipID = selectedClipID, let clip = selectedClip else {
            fail("先在时间轴上点一个片段，再修剪。")
            return
        }
        let oneSecond = try RationalTime(num: 1, den: 1)
        let newDuration = try clip.destRange.duration - oneSecond
        guard newDuration > .zero else {
            fail("这个片段已经不能再缩短了。")
            return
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
    }

    // MARK: - Helpers

    private func clips(in trackID: TrackID) -> [Clip] {
        project.sequences
            .first { $0.id == sequenceID }?
            .tracks
            .first { $0.id == trackID }?
            .clips ?? []
    }

    private func containsClip(_ id: ClipID) -> Bool {
        (videoClips + audioClips).contains { $0.id == id }
    }

    private func succeed(_ message: String) {
        statusMessage = "\(message) 当前视频轨 \(videoClips.count) 个片段。"
        statusIsError = false
    }

    private func fail(_ message: String) {
        statusMessage = message
        statusIsError = true
    }

    private func message(for error: TimelineEditError) -> String {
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
        }
    }

    private func secondsText(_ time: RationalTime) -> String {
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
