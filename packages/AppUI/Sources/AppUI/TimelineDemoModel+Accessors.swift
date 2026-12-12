import Foundation
import TimelineCore

extension TimelineDemoModel {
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

    func generalMessage(for error: TimelineEditError) -> String {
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

}
