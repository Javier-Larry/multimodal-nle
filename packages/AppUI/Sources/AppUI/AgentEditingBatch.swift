import AVFoundation
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore
// swiftlint:disable file_length

/// Batch clip edits: move, remove, add, import, swap and formatting.
extension TimelineDemoModel {
    // MARK: move_clips
// swiftlint:disable:next cyclomatic_complexity function_body_length
    func moveClipsTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        let seconds = try agentNumber("start_seconds", arguments) ?? -1
        let start = try agentTime(seconds, name: "start_seconds")
        let follow = agentBool("follow_links", arguments) ?? true
        let targets = try agentTrackingClipLocations(
            try agentRequestedClipIDs(arguments),
            in: try agentSequence()
        )
        var sequence = try agentSequence()
        let primaries = targets.map(\.clip)
        var moving: [Clip] = primaries
        if follow {
            let groups = Set(primaries.compactMap(\.linkGroupID))
            if !groups.isEmpty {
                let partners = sequence.tracks.flatMap(\.clips).filter { clip in
                    clip.linkGroupID.map(groups.contains) ?? false
                }
                let existing = Set(moving.map(\.id))
                moving.append(contentsOf: partners.filter { !existing.contains($0.id) })
            }
        }
        let delta = try agentDelta(from: primaries[0].destRange.start, to: start)
        let requestedTrack = stringArgument("track_id", arguments)
        if requestedTrack != nil, primaries.count != 1 {
            throw BottomLayerFailure.message("指定 track_id 换轨时只能移动一个主片段。")
        }
        let primaryIDs = Set(primaries.map(\.id))
        let movingIDs = Set(moving.map(\.id))
        for track in sequence.tracks where track.clips.contains(where: { movingIDs.contains($0.id) }) {
            guard !track.isLocked else {
                throw BottomLayerFailure.message("轨道「\(track.name)」已锁定，不能移动片段。")
            }
        }
        var placements: [(trackID: TrackID, clip: Clip)] = []
        for clip in moving {
            guard let location = agentClipLocation(clip.id, in: sequence) else { continue }
            let shifted = try agentShift(clip.destRange, by: delta)
            guard shifted.end > .zero, shifted.start >= .zero else {
                throw BottomLayerFailure.message("移动后片段起点不能为负。")
            }
            var destination = location.trackID
            if primaryIDs.contains(clip.id), let requestedTrack {
                guard let track = sequence.tracks.first(where: { $0.id.description == requestedTrack }) else {
                    throw BottomLayerFailure.message("target track_id 不存在：\(requestedTrack)")
                }
                guard track.kind == .video else {
                    throw BottomLayerFailure.message("目前只支持把片段移动到视频轨。")
                }
                destination = track.id
            }
            let next = try rebuiltClip(clip, destRange: shifted)
            placements.append((destination, next))
        }
        var working = sequence
        for track in sequence.tracks where track.clips.contains(where: { movingIDs.contains($0.id) }) {
            let remaining = track.clips.filter { !movingIDs.contains($0.id) }
            working = try rebuildingTrack(track.id, clips: remaining, in: working)
        }
        for placement in placements {
            guard let track = working.tracks.first(where: { $0.id == placement.trackID }) else {
                throw BottomLayerFailure.message("目标轨道不存在。")
            }
            working = try rebuildingTrack(
                track.id,
                clips: track.clips + [placement.clip],
                in: working
            )
        }
        let newProject = try agentWithSequence(working)
        _ = commitBottomLayerEdit(project: newProject)
        return try jsonString([
            "moved_clip_ids": placements.map { $0.clip.id.description },
            "start_seconds": EditTime.seconds(start),
            "timeline_version": bridgeTimelineVersion
        ])
    }

    // MARK: remove_clips

    func removeClipsTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        let sequence = try agentSequence()
        let locations = try agentTrackingClipLocations(
            try agentRequestedClipIDs(arguments),
            in: sequence
        )
        let ids = Set(locations.map(\.clip.id))
        let ripple = agentBool("ripple", arguments) ?? false
        if ripple {
            let ranges = mergedAgentRanges(locations.map(\.clip.destRange))
            let newProject: Project
            do {
                newProject = try project.rippleDeletingRanges(ranges, in: sequence.id)
            } catch {
                throw BottomLayerFailure.message("ripple 删除失败：\(error.localizedDescription)")
            }
            if let selectedClipID, ids.contains(selectedClipID) { self.selectedClipID = nil }
            _ = commitBottomLayerEdit(project: newProject)
        } else {
            var working = sequence
            for track in sequence.tracks where track.clips.contains(where: { ids.contains($0.id) }) {
                guard !track.isLocked else {
                    throw BottomLayerFailure.message("轨道「\(track.name)」已锁定，不能删除片段。")
                }
                working = try rebuildingTrack(
                    track.id,
                    clips: track.clips.filter { !ids.contains($0.id) },
                    in: working
                )
            }
            if let selectedClipID, ids.contains(selectedClipID) { self.selectedClipID = nil }
            _ = commitBottomLayerEdit(project: try agentWithSequence(working))
        }
        return try jsonString([
            "removed_clip_ids": locations.map { $0.clip.id.description },
            "ripple": ripple,
            "timeline_version": bridgeTimelineVersion
        ])
    }

    private func mergedAgentRanges(_ ranges: [TimeRange]) -> [TimeRange] {
        let sorted = ranges.filter { !$0.isEmpty }.sorted { $0.start < $1.start }
        var merged: [TimeRange] = []
        for range in sorted {
            if let last = merged.last, range.start <= last.end {
                let end = max(last.end, range.end)
                if let union = try? TimeRange(start: last.start, end: end) {
                    merged[merged.count - 1] = union
                }
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    // MARK: add_clips / import_media
// swiftlint:disable:next cyclomatic_complexity function_body_length
    func addClipsTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        guard case let .object(fields) = arguments,
              case let .array(rawItems)? = fields["clips"], !rawItems.isEmpty else {
            throw BottomLayerFailure.message("add_clips 需要非空的 clips 数组。")
        }
        var workingProject = project
        var sequence = try agentSequence()
// swiftlint:disable:next large_tuple
        var added: [(ClipID, TrackID, Double)] = []
        for (index, raw) in rawItems.enumerated() {
            guard case let .object(item) = raw, let assetRaw = stringArgument("asset_id", raw) else {
                throw BottomLayerFailure.message("clips[\(index)] 缺少 asset_id。")
            }
            guard let assetID = assetURLs.keys.first(where: { $0.description == assetRaw }) else {
                throw BottomLayerFailure.message("素材不存在：\(assetRaw)。请先用 manage_project import_media 导入。")
            }
            let kind = try agentAssetKind(assetID)
            let clipID = ClipID()
            let sourceIn = try agentTime(
                agentNumber("source_in_seconds", raw) ?? 0,
                name: "source_in_seconds"
            )
            let sourceDuration: RationalTime
            if let explicit = try agentNumber("duration_seconds", raw) {
                sourceDuration = try agentTime(explicit, name: "duration_seconds")
                guard sourceDuration > .zero else {
                    throw BottomLayerFailure.message("clips[\(index)].duration_seconds 必须大于 0。")
                }
            } else if let known = assetDurations[assetID], known > .zero {
                sourceDuration = known
            } else if kind == .image {
                sourceDuration = try agentTime(3, name: "duration")
            } else {
                throw BottomLayerFailure.message("素材 \(assetRaw) 没有可用时长，请传 duration_seconds。")
            }
            let track: Track
            do {
                track = try agentEnsureTrack(
                    kind: agentIsAudioURL(assetURLs[assetID]) ? .audio : .video,
                    requested: stringArgument("track_id", raw),
                    in: &sequence
                )
            } catch let failure as BottomLayerFailure {
                throw failure
            }
            guard !track.isLocked else {
                throw BottomLayerFailure.message("轨道「\(track.name)」已锁定。")
            }
            let mode = stringArgument("mode", raw) ?? "append"
            guard ["insert", "overwrite", "append"].contains(mode) else {
                throw BottomLayerFailure.message("clips[\(index)].mode 不支持：\(mode)。")
            }
            let trackEnd = track.clips.map(\.destRange.end).max() ?? .zero
            let start: RationalTime
            if let explicit = try agentNumber("start_seconds", raw) {
                start = try agentTime(explicit, name: "start_seconds")
            } else if mode == "append" {
                start = trackEnd
            } else {
                throw BottomLayerFailure.message("mode=\(mode) 需要 start_seconds。")
            }
            let effectiveStart = mode == "append" ? max(start, trackEnd) : start
            let sourceRange: TimeRange
            let destRange: TimeRange
            do {
                let end = try sourceIn + sourceDuration
                sourceRange = try kind == .image
                    ? TimeRange(start: .zero, end: sourceDuration)
                    : TimeRange(start: sourceIn, end: end)
                let destEnd = try effectiveStart + sourceDuration
                destRange = try TimeRange(start: effectiveStart, end: destEnd)
            } catch {
                throw BottomLayerFailure.message("片段时间范围无效或溢出。")
            }
            let updatedProject: Project
            do {
                if mode == "insert" {
                    updatedProject = try workingProject.insertingClip(
                        assetID: assetID, sourceRange: sourceRange,
                        at: effectiveStart, in: sequence.id, track: track.id,
                        id: clipID, sourceKind: kind
                    )
                } else {
                    updatedProject = try workingProject.overwritingClip(
                        assetID: assetID, sourceRange: sourceRange,
                        destRange: destRange, in: sequence.id, track: track.id,
                        id: clipID, sourceKind: kind
                    )
                }
            } catch {
                throw BottomLayerFailure.message("加入片段失败：\(error.localizedDescription)")
            }
            workingProject = updatedProject
            guard let next = workingProject.sequences.first(where: { $0.id == sequence.id }) else {
                throw BottomLayerFailure.message("序列丢失。")
            }
            sequence = next
            added.append((clipID, track.id, EditTime.seconds(effectiveStart)))
        }
        _ = commitBottomLayerEdit(project: workingProject)
        return try jsonString([
            "added": added.map { item -> [String: Any] in
                ["clip_id": item.0.description, "track_id": item.1.description, "start_seconds": item.2]
            },
            "timeline_version": bridgeTimelineVersion
        ])
    }

    func agentEnsureTrack(
        kind: TrackKind,
        requested: String?,
        in sequence: inout Sequence
    ) throws -> Track {
        if let requested {
            guard let track = sequence.tracks.first(where: { $0.id.description == requested }) else {
                throw BottomLayerFailure.message("track_id 不存在：\(requested)")
            }
            guard track.kind == kind else {
                throw BottomLayerFailure.message("片段类型与目标轨道类型不一致。")
            }
            return track
        }
        if let existing = sequence.tracks.first(where: { $0.kind == kind }) {
            return existing
        }
        let name: String
        if kind == .audio {
            name = "A\(sequence.tracks.filter { $0.kind == .audio }.count + 1) · 音频"
        } else {
            name = "V\(sequence.tracks.filter { $0.kind == .video }.count + 1) · 视频"
        }
        let track: Track
        do {
            track = try Track(kind: kind, name: name)
            var tracks = sequence.tracks
            if kind == .video { tracks.insert(track, at: 0) } else { tracks.append(track) }
            sequence = try Sequence(
                id: sequence.id,
                name: sequence.name,
                frameRate: sequence.frameRate,
                tracks: tracks,
                markers: sequence.markers
            )
        } catch {
            throw BottomLayerFailure.message("创建轨道失败：\(error.localizedDescription)")
        }
        return track
    }

    func agentAssetKind(_ assetID: AssetID) throws -> ClipSourceKind {
        if let known = assetKinds[assetID] { return known }
        guard let url = assetURLs[assetID] else {
            throw BottomLayerFailure.message("素材不存在：\(assetID.description)")
        }
        if StillAssetSupport.isImage(url) { return .image }
        let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "flac", "caf"]
        return .video
    }
// swiftlint:disable:next cyclomatic_complexity function_body_length
    func importMediaTool(_ arguments: JSONValue) async throws -> String {
        guard let rawPaths = try agentStringArray("paths", arguments), !rawPaths.isEmpty else {
            throw BottomLayerFailure.message("import_media 需要非空的 paths 数组。")
        }
        var workingProject = project
        var sequence = try agentSequence()
        var newAssets = assetURLs
        var newDurations = assetDurations
        var newKinds = assetKinds
// swiftlint:disable:next large_tuple
        var imported: [(AssetID, ClipID, String)] = []
        for raw in rawPaths {
            let url = raw.hasPrefix("/")
                ? URL(fileURLWithPath: raw).standardizedFileURL
                : bottomLayerRoot().appendingPathComponent(raw).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw BottomLayerFailure.message("找不到素材文件：\(url.path)")
            }
            let kind = try agentAssetKind(url: url)
            let duration: RationalTime
            if kind == .image {
                duration = try agentTime(3, name: "duration")
            } else {
                do {
                    duration = try await Self.duration(of: url)
                } catch {
                    throw BottomLayerFailure.message("无法读取时长：\(url.lastPathComponent)")
                }
            }
            guard duration > .zero else {
                throw BottomLayerFailure.message("素材时长为 0：\(url.lastPathComponent)")
            }
            let assetID = AssetID()
            let clipID = ClipID()
            let track: Track
            do {
                track = try agentEnsureTrack(
                    kind: agentIsAudioURL(url) ? .audio : .video,
                    requested: nil,
                    in: &sequence
                )
            } catch let failure as BottomLayerFailure {
                throw failure
            }
            guard !track.isLocked else {
                throw BottomLayerFailure.message("目标轨道「\(track.name)」已锁定。")
            }
            let start = track.clips.map(\.destRange.end).max() ?? .zero
            let destRange: TimeRange
            do {
                destRange = try TimeRange(start: start, end: start + duration)
            } catch {
                throw BottomLayerFailure.message("片段时长无效。")
            }
            let updatedProject: Project
            do {
                let insertedTrackProject = try agentWithSequence(sequence)
                updatedProject = try insertedTrackProject.overwritingClip(
                    assetID: assetID, sourceRange: destRange, destRange: destRange,
                    in: sequence.id, track: track.id, id: clipID, sourceKind: kind
                )
            } catch {
                throw BottomLayerFailure.message("导入片段失败：\(error.localizedDescription)")
            }
            workingProject = updatedProject
            guard let next = workingProject.sequences.first(where: { $0.id == sequence.id }) else {
                throw BottomLayerFailure.message("序列丢失。")
            }
            sequence = next
            newAssets[assetID] = url
            newDurations[assetID] = duration
            newKinds[assetID] = kind
            imported.append((assetID, clipID, url.lastPathComponent))
        }
        _ = commitBottomLayerEdit(project: workingProject, assets: newAssets)
        assetDurations = newDurations
        assetKinds = newKinds
        return try jsonString([
            "imported": imported.map { item -> [String: Any] in
                ["asset_id": item.0.description, "clip_id": item.1.description, "name": item.2]
            },
            "timeline_version": bridgeTimelineVersion
        ])
    }

    func agentAssetKind(url: URL) throws -> ClipSourceKind {
        if StillAssetSupport.isImage(url) { return .image }
        let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "flac", "caf"]
        return .video
    }

    func agentIsAudioURL(_ url: URL?) -> Bool {
        guard let url else { return false }
        let audioExtensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "flac", "caf"]
        return audioExtensions.contains(url.pathExtension.lowercased())
    }

}
// swiftlint:enable file_length
