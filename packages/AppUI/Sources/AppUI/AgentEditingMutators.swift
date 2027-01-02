import AVFoundation
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Clip-level mutators for the workspace editing tools. Each one edits a copy
/// of the active sequence and commits once through the shared undo path.
extension TimelineDemoModel {
    func agentRequestedClipIDs(_ arguments: JSONValue) throws -> [ClipID] {
        var raws = try agentStringArray("clip_ids", arguments) ?? []
        if let single = stringArgument("clip_id", arguments) { raws.insert(single, at: 0) }
        var seen = Set<ClipID>()
        var ids: [ClipID] = []
        for raw in raws {
            guard let uuid = UUID(uuidString: raw) else {
                throw BottomLayerFailure.message("clip_id 不是合法 UUID：\(raw)")
            }
            let id = ClipID(rawValue: uuid)
            if seen.insert(id).inserted { ids.append(id) }
        }
        guard !ids.isEmpty else {
            throw BottomLayerFailure.message("需要 clip_id 或 clip_ids。")
        }
        return ids
    }

    func agentOptionalClipID(_ arguments: JSONValue) throws -> ClipID? {
        guard let raw = stringArgument("clip_id", arguments) else { return nil }
        guard let uuid = UUID(uuidString: raw) else {
            throw BottomLayerFailure.message("clip_id 不是合法 UUID：\(raw)")
        }
        return ClipID(rawValue: uuid)
    }

    func agentStringArray(
        _ name: String,
        _ arguments: JSONValue
    ) throws -> [String]? {
        guard case let .object(fields) = arguments, let raw = fields[name] else { return nil }
        guard case let .array(items) = raw else {
            throw BottomLayerFailure.message("参数 \(name) 必须是字符串数组。")
        }
        return try items.map { item in
            guard case let .string(value) = item else {
                throw BottomLayerFailure.message("参数 \(name) 必须是字符串数组。")
            }
            return value
        }
    }

    func agentBool(_ name: String, _ arguments: JSONValue) -> Bool? {
        guard case let .object(fields) = arguments, case let .bool(value)? = fields[name] else {
            return nil
        }
        return value
    }

    func agentNumber(_ name: String, _ arguments: JSONValue) throws -> Double? {
        guard case let .object(fields) = arguments, fields[name] != nil else { return nil }
        guard let value = doubleArgument(name, arguments) else {
            throw BottomLayerFailure.message("参数 \(name) 必须是数字。")
        }
        return value
    }

    func agentDelta(from old: RationalTime, to new: RationalTime) throws -> RationalTime {
        do {
            return try new - old
        } catch {
            throw BottomLayerFailure.message("时间计算溢出。")
        }
    }

    func agentShift(_ range: TimeRange, by delta: RationalTime) throws -> TimeRange {
        do {
            return try TimeRange(start: range.start + delta, end: range.end + delta)
        } catch {
            throw BottomLayerFailure.message("移动后的时间范围无效或越界。")
        }
    }

    func agentClipLocation(
        _ id: ClipID,
        in sequence: Sequence
    ) -> (trackID: TrackID, clip: Clip)? {
        for track in sequence.tracks {
            if let clip = track.clips.first(where: { $0.id == id }) {
                return (track.id, clip)
            }
        }
        return nil
    }

    func agentWithSequence(_ updated: Sequence) throws -> Project {
        try replacingSequenceInProject(updated)
    }

    func agentTrackingClipLocations(
        _ ids: [ClipID],
        in sequence: Sequence
    ) throws -> [(trackID: TrackID, clip: Clip)] {
        var found: [(trackID: TrackID, clip: Clip)] = []
        for id in ids {
            guard let location = agentClipLocation(id, in: sequence) else {
                throw BottomLayerFailure.message("找不到片段 \(id.description)。")
            }
            found.append(location)
        }
        return found
    }

    // MARK: swap_clip_media / copy_clip_settings

// swiftlint:disable:next function_body_length
    func swapClipMediaTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        let sequence = try agentSequence()
        let ids = try agentRequestedClipIDs(arguments)
        guard let clipID = ids.first, ids.count == 1 else {
            throw BottomLayerFailure.message("swap_clip_media 需要一个 clip_id。")
        }
        guard let rawAsset = stringArgument("asset_id", arguments),
              let assetID = assetURLs.keys.first(where: { $0.description == rawAsset }) else {
            throw BottomLayerFailure.message("asset_id 不存在。")
        }
        let location = try agentTrackingClipLocations([clipID], in: sequence)[0]
        guard location.clip.sourceKind != .text, location.clip.nestedSequenceID == nil else {
            throw BottomLayerFailure.message("文字或嵌套序列片段不能换媒体。")
        }
        guard let track = sequence.tracks.first(where: { $0.id == location.trackID }), !track.isLocked else {
            throw BottomLayerFailure.message("片段所在轨道已锁定。")
        }
        let kind = try agentAssetKind(assetID)
        let isAudio = agentIsAudioURL(assetURLs[assetID])
        guard isAudio == (track.kind == .audio) else {
            throw BottomLayerFailure.message("新素材类型与轨道不一致。")
        }
        let sourceIn = try agentTime(agentNumber("source_in_seconds", arguments) ?? 0, name: "source_in_seconds")
        let keep = agentBool("keep_duration", arguments) ?? true
        let sourceDuration: RationalTime
        if keep {
            sourceDuration = location.clip.destRange.duration
        } else {
            guard let total = assetDurations[assetID], total > sourceIn else {
                throw BottomLayerFailure.message("素材时长未知或 source_in_seconds 超出素材时长。")
            }
            do { sourceDuration = try total - sourceIn } catch {
                throw BottomLayerFailure.message("时间计算溢出。")
            }
            guard sourceDuration > .zero else {
                throw BottomLayerFailure.message("新素材剩余时长必须大于 0。")
            }
        }
        let sourceRange: TimeRange
        let destRange: TimeRange
        do {
            sourceRange = try kind == .image
                ? TimeRange(start: .zero, end: sourceDuration)
                : TimeRange(start: sourceIn, end: sourceIn + sourceDuration)
            destRange = try keep
                ? location.clip.destRange
                : TimeRange(start: location.clip.destRange.start, end: location.clip.destRange.start + sourceDuration)
        } catch {
            throw BottomLayerFailure.message("时间范围无效或溢出。")
        }
        let next = try rebuiltClip(
            location.clip,
            destRange: destRange,
            assetID: assetID,
            sourceRange: sourceRange,
            sourceKind: kind
        )
        let working = try rebuildingTrack(track.id, clips: track.clips.map { $0.id == clipID ? next : $0 }, in: sequence)
        _ = commitBottomLayerEdit(project: try agentWithSequence(working))
        return try jsonString([
            "clip_id": clipID.description,
            "asset_id": assetID.description,
            "start_seconds": EditTime.seconds(destRange.start),
            "duration_seconds": EditTime.seconds(destRange.duration),
            "timeline_version": bridgeTimelineVersion
        ])
    }

// swiftlint:disable:next function_body_length
    func copyClipSettingsTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        let sequence = try agentSequence()
        guard let rawSource = stringArgument("source_clip_id", arguments),
              let sourceUUID = UUID(uuidString: rawSource),
              let sourceLocation = agentClipLocation(ClipID(rawValue: sourceUUID), in: sequence) else {
            throw BottomLayerFailure.message("source_clip_id 不存在。")
        }
        guard let rawTargets = try agentStringArray("target_clip_ids", arguments),
              !rawTargets.isEmpty else {
            throw BottomLayerFailure.message("copy_clip_settings 需要 target_clip_ids。")
        }
        let targetIDs: [ClipID] = try rawTargets.map { raw in
            guard let uuid = UUID(uuidString: raw) else {
                throw BottomLayerFailure.message("target_clip_ids 含非法 UUID：\(raw)")
            }
            return ClipID(rawValue: uuid)
        }
        let targets = try agentTrackingClipLocations(targetIDs, in: sequence)
        let source = sourceLocation.clip
        var working = sequence
        for target in targets {
            guard target.clip.id != source.id else { continue }
            guard let track = working.tracks.first(where: { $0.id == target.trackID }), !track.isLocked else {
                throw BottomLayerFailure.message("目标轨道已锁定。")
            }
            let copiedText = target.clip.sourceKind == .text ? (source.text ?? target.clip.text) : nil
            let next: Clip
            do {
                next = try Clip(
                    id: target.clip.id,
                    assetID: target.clip.assetID,
                    sourceKind: target.clip.sourceKind,
                    text: copiedText,
                    nestedSequenceID: target.clip.nestedSequenceID,
                    sourceRange: target.clip.sourceRange,
                    destRange: target.clip.destRange,
                    audioMode: source.audioMode,
                    speed: target.clip.speed,
                    transform: source.transform,
                    blendMode: source.blendMode,
                    transitionOut: source.transitionOut,
                    animation: source.animation,
                    audio: source.audio,
                    color: source.color,
                    lut: source.lut,
                    chromaKey: source.chromaKey,
                    secondaryGrade: source.secondaryGrade,
                    masks: source.masks,
                    effects: source.effects,
                    linkGroupID: target.clip.linkGroupID
                )
            } catch {
                throw BottomLayerFailure.message("复制设置失败：\(error.localizedDescription)")
            }
            working = try rebuildingTrack(
                target.trackID,
                clips: track.clips.map { $0.id == target.clip.id ? next : $0 },
                in: working
            )
        }
        _ = commitBottomLayerEdit(project: try agentWithSequence(working))
        return try jsonString([
            "source_clip_id": source.id.description,
            "target_clip_ids": targets.map { $0.clip.id.description },
            "timeline_version": bridgeTimelineVersion
        ])
    }
}
