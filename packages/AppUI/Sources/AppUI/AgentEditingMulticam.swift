// swiftlint:disable file_length
import AutoEdit
import EditTools
import Foundation
import TimelineCore

/// Multi-camera groups reuse the existing `linkGroupID` on clips and the
/// per-track hidden flag. No new timeline schema is needed: a group is any
/// link group with at least two visual clips on distinct video tracks.
extension TimelineDemoModel {
    struct AgentMulticamCam {
        let clipID: ClipID
        let trackID: TrackID
        let trackName: String
        let trackIndex: Int
        let trackHidden: Bool
        let assetID: AssetID
        let start: RationalTime
        let end: RationalTime
    }

    struct AgentMulticamGroup {
        let groupID: UUID
        let cams: [AgentMulticamCam]
    }

    func agentMulticamGroups(in sequence: Sequence) -> [AgentMulticamGroup] {
        var grouped: [UUID: [AgentMulticamCam]] = [:]
        for (trackIndex, track) in sequence.tracks.enumerated() where track.kind == .video {
            for clip in track.clips {
                guard let groupID = clip.linkGroupID,
                      clip.sourceKind != .text,
                      clip.nestedSequenceID == nil else { continue }
                grouped[groupID, default: []].append(
                    AgentMulticamCam(
                        clipID: clip.id,
                        trackID: track.id,
                        trackName: track.name,
                        trackIndex: trackIndex,
                        trackHidden: track.isHidden,
                        assetID: clip.assetID,
                        start: clip.destRange.start,
                        end: clip.destRange.end
                    )
                )
            }
        }
        return grouped.compactMap { groupID, cams in
            let trackIDs = Set(cams.map(\.trackID))
            guard cams.count >= 2, trackIDs.count >= 2 else { return nil }
            return AgentMulticamGroup(
                groupID: groupID,
                cams: cams.sorted { $0.trackIndex < $1.trackIndex }
            )
        }
        .sorted { $0.groupID.uuidString < $1.groupID.uuidString }
    }

    private func agentMulticamRow(_ group: AgentMulticamGroup) -> [String: Any] {
        let visible = group.cams.filter { !$0.trackHidden }
        let active = visible.first
        return [
            "group_id": group.groupID.uuidString,
            "camera_count": group.cams.count,
            "active_clip_id": active?.clipID.description as Any,
            "active_track_id": active?.trackID.description as Any,
            "visible_count": visible.count,
            "cams": group.cams.map { cam -> [String: Any] in
                [
                    "clip_id": cam.clipID.description,
                    "track_id": cam.trackID.description,
                    "track_name": cam.trackName,
                    "asset_id": cam.assetID.description,
                    "asset_name": assetURLs[cam.assetID]?.lastPathComponent ?? "",
                    "start_seconds": EditTime.seconds(cam.start),
                    "end_seconds": EditTime.seconds(cam.end),
                    "visible": !cam.trackHidden,
                    "is_active": cam.clipID == active?.clipID
                ]
            }
        ]
    }

    func getMulticamTool(_ arguments: JSONValue) throws -> String {
        let sequence = try agentSequence()
        let groups = agentMulticamGroups(in: sequence)
        if let requested = stringArgument("group_id", arguments) {
            guard let group = groups.first(where: { $0.groupID.uuidString == requested }) else {
                throw BottomLayerFailure.message("多机位组不存在：\(requested)。")
            }
            return try jsonString(agentMulticamRow(group))
        }
        return try jsonString(["groups": groups.map(agentMulticamRow)])
    }

    func manageMulticamTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        guard let action = stringArgument("action", arguments) else {
            throw BottomLayerFailure.message("manage_multicam 需要 action。")
        }
        let sequence = try agentSequence()
        switch action {
        case "create":
            return try agentCreateMulticam(arguments, sequence: sequence)
        case "unlink":
            guard let rawGroup = stringArgument("group_id", arguments),
                  let groupID = UUID(uuidString: rawGroup) else {
                throw BottomLayerFailure.message("unlink 需要 group_id。")
            }
            guard let group = agentMulticamGroups(in: sequence).first(where: { $0.groupID == groupID }) else {
                throw BottomLayerFailure.message("多机位组不存在：\(rawGroup)。")
            }
            var working = project
            for cam in group.cams {
                guard let track = sequence.tracks.first(where: { $0.id == cam.trackID }), !track.isLocked else {
                    throw BottomLayerFailure.message("机位轨道已锁定，未修改多机位组。")
                }
                working = try agentApplyMulticamEdit {
                    try working.settingClipLinkGroupID(cam.clipID, to: nil)
                }
                working = try agentApplyMulticamEdit {
                    try working.updatingTrack(cam.trackID, in: sequence.id, isHidden: false)
                }
            }
            _ = commitBottomLayerEdit(project: working)
            return try jsonString([
                "action": "unlink",
                "group_id": rawGroup,
                "timeline_version": bridgeTimelineVersion
            ])
        case "set_active":
            guard let rawClip = stringArgument("clip_id", arguments),
                  let uuid = UUID(uuidString: rawClip) else {
                throw BottomLayerFailure.message("set_active 需要 clip_id。")
            }
            return try agentChangeCam(clipID: ClipID(rawValue: uuid), sequence: sequence)
        default:
            throw BottomLayerFailure.message("action 不支持：\(action)。可选 create / set_active / unlink。")
        }
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private func agentCreateMulticam(_ arguments: JSONValue, sequence: Sequence) throws -> String {
        let groupID = UUID()
        var working = project
        var createdClipIDs: [ClipID] = []
        var cameraTrackIDs: [TrackID] = []
        var rawAngles: [JSONValue] = []
        if case let .object(fields) = arguments, case let .array(items)? = fields["angles"] {
            rawAngles = items
        }
        if !rawAngles.isEmpty {
            guard rawAngles.count >= 2 else {
                throw BottomLayerFailure.message("多机位至少需要 2 个机位。")
            }
            guard let rawStart = try agentNumber("start_seconds", arguments) else {
                throw BottomLayerFailure.message("按素材创建多机位需要 start_seconds。")
            }
            let start = try agentTime(rawStart, name: "start_seconds")
            for (index, raw) in rawAngles.enumerated() {
                guard let assetRaw = stringArgument("asset_id", raw) else {
                    throw BottomLayerFailure.message("angles[\(index)] 缺少 asset_id。")
                }
                guard let assetID = assetURLs.keys.first(where: { $0.description == assetRaw }) else {
                    throw BottomLayerFailure.message("素材不存在：\(assetRaw)。")
                }
                let kind = try agentAssetKind(assetID)
                guard !agentIsAudioURL(assetURLs[assetID]) else {
                    throw BottomLayerFailure.message("angles[\(index)] 是音频；机位只能是视频或图片。")
                }
                let sourceIn: RationalTime
                if kind == .image {
                    sourceIn = .zero
                } else {
                    sourceIn = try agentTime(
                        try agentNumber("source_in_seconds", raw) ?? 0,
                        name: "source_in_seconds"
                    )
                }
                let duration: RationalTime
                if let explicit = try agentNumber("duration_seconds", raw) {
                    duration = try agentTime(explicit, name: "duration_seconds")
                } else if let known = assetDurations[assetID], known > sourceIn {
                    do { duration = try known - sourceIn } catch {
                        throw BottomLayerFailure.message("素材时长计算失败。")
                    }
                } else {
                    throw BottomLayerFailure.message("angles[\(index)] 需要 duration_seconds。")
                }
                guard duration > .zero else {
                    throw BottomLayerFailure.message("angles[\(index)] 的时长必须大于 0。")
                }
                if kind != .image, let known = assetDurations[assetID] {
                    guard let sourceEnd = try? sourceIn + duration, sourceEnd <= known else {
                        throw BottomLayerFailure.message("angles[\(index)] 的素材范围超出素材时长。")
                    }
                }
                guard let sourceEnd = try? sourceIn + duration, let destEnd = try? start + duration else {
                    throw BottomLayerFailure.message("angles[\(index)] 的时间范围溢出。")
                }
                let sourceRange = try TimeRange(
                    start: sourceIn,
                    end: sourceEnd
                )
                let destRange = try TimeRange(start: start, end: destEnd)
                let assetName = assetURLs[assetID]?.lastPathComponent ?? "素材"
                do {
                    working = try working.addingTrack(
                        kind: .video,
                        name: "机位 \(index + 1) · \(assetName)",
                        in: sequence.id
                    )
                    guard let updatedSequence = working.sequences.first(where: { $0.id == sequence.id }),
                          let newTrack = updatedSequence.tracks.first else {
                        throw BottomLayerFailure.message("创建机位轨道失败。")
                    }
                    working = try working.overwritingClip(
                        assetID: assetID,
                        sourceRange: sourceRange,
                        destRange: destRange,
                        in: sequence.id,
                        track: newTrack.id,
                        sourceKind: kind,
                        linkGroupID: groupID
                    )
                    cameraTrackIDs.append(newTrack.id)
                    if let created = working.sequences
                        .first(where: { $0.id == sequence.id })?
                        .tracks.first(where: { $0.id == newTrack.id })?
                        .clips.first {
                        createdClipIDs.append(created.id)
                    }
                } catch let failure as BottomLayerFailure {
                    throw failure
                } catch {
                    throw BottomLayerFailure.message("创建机位失败：\(error.localizedDescription)")
                }
            }
        } else if let rawIDs = try agentStringArray("clip_ids", arguments), rawIDs.count >= 2 {
            let ids = try agentRequestedClipIDs(
                .object(["clip_ids": .array(rawIDs.map { .string($0) })])
            )
            let locations = try agentTrackingClipLocations(ids, in: sequence)
            var tracksSeen = Set<TrackID>()
            for (index, location) in locations.enumerated() {
                guard tracksSeen.insert(location.trackID).inserted else {
                    throw BottomLayerFailure.message("每个机位片段必须位于不同轨道；\(location.clip.id) 与其他机位共用轨道。")
                }
                guard let track = sequence.tracks.first(where: { $0.id == location.trackID }), !track.isLocked else {
                    throw BottomLayerFailure.message("机位轨道已锁定。")
                }
                guard track.kind == .video,
                      location.clip.sourceKind == .video || location.clip.sourceKind == .image,
                      location.clip.nestedSequenceID == nil else {
                    throw BottomLayerFailure.message("多机位片段必须是视频轨上的视频或图片。")
                }
                guard track.clips.count == 1 else {
                    throw BottomLayerFailure.message("轨道「\(track.name)」还包含其他片段；为避免切换机位时误隐藏，请先移到独立轨道。")
                }
                guard location.clip.destRange == locations[0].clip.destRange else {
                    throw BottomLayerFailure.message("所有机位片段必须具有相同的起止时间（可先用 sync_clips 对齐）。")
                }
                _ = index
                cameraTrackIDs.append(location.trackID)
                createdClipIDs.append(location.clip.id)
            }
            for id in ids {
                working = try agentApplyMulticamEdit {
                    try working.settingClipLinkGroupID(id, to: groupID)
                }
            }
        } else {
            throw BottomLayerFailure.message("create 需要 angles 数组（至少 2 项）或 clip_ids（至少 2 个不同轨道上的片段）。")
        }
        // Only the first camera track stays visible; the rest are hidden so the
        // active camera is unambiguous and switchable through change_cam.
        for (index, trackID) in cameraTrackIDs.enumerated() where index > 0 {
            working = try agentApplyMulticamEdit {
                try working.updatingTrack(trackID, in: sequence.id, isHidden: true)
            }
        }
        _ = commitBottomLayerEdit(project: working)
        guard let updated = project.sequences.first(where: { $0.id == sequence.id }),
              let group = agentMulticamGroups(in: updated).first(where: { $0.groupID == groupID }) else {
            throw BottomLayerFailure.message("多机位组已创建但无法读取。")
        }
        var row = agentMulticamRow(group)
        row["action"] = "create"
        row["timeline_version"] = bridgeTimelineVersion
        return try jsonString(row)
    }

    func changeCamTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        guard let rawClip = stringArgument("clip_id", arguments),
              let uuid = UUID(uuidString: rawClip) else {
            throw BottomLayerFailure.message("change_cam 需要 clip_id（要切到的机位片段）。")
        }
        return try agentChangeCam(
            clipID: ClipID(rawValue: uuid),
            sequence: try agentSequence()
        )
    }

    private func agentChangeCam(clipID: ClipID, sequence: Sequence) throws -> String {
        guard let group = agentMulticamGroups(in: sequence).first(where: { group in
            group.cams.contains(where: { $0.clipID == clipID })
        }) else {
            throw BottomLayerFailure.message("该片段不属于任何多机位组（至少两个机位）。")
        }
        guard let target = group.cams.first(where: { $0.clipID == clipID }) else {
            throw BottomLayerFailure.message("目标机位不存在。")
        }
        let groupClipIDs = Set(group.cams.map(\.clipID))
        for cam in group.cams {
            guard let track = sequence.tracks.first(where: { $0.id == cam.trackID }) else {
                throw BottomLayerFailure.message("机位轨道丢失。")
            }
            guard !track.isLocked else {
                throw BottomLayerFailure.message("机位轨道「\(track.name)」已锁定，未切换。")
            }
            guard track.clips.allSatisfy({ groupClipIDs.contains($0.id) }) else {
                throw BottomLayerFailure.message("轨道「\(track.name)」还包含非多机位片段；为免误隐藏，未切换。请把机位移到独立轨道。")
            }
        }
        var working = project
        for cam in group.cams {
            let shouldHide = cam.trackID != target.trackID
            working = try agentApplyMulticamEdit {
                try working.updatingTrack(cam.trackID, in: sequence.id, isHidden: shouldHide)
            }
        }
        _ = commitBottomLayerEdit(project: working)
        guard let updated = project.sequences.first(where: { $0.id == sequence.id }),
              let updatedGroup = agentMulticamGroups(in: updated).first(where: { $0.groupID == group.groupID }) else {
            throw BottomLayerFailure.message("切换后无法读取多机位组。")
        }
        var row = agentMulticamRow(updatedGroup)
        row["action"] = "change_cam"
        row["timeline_version"] = bridgeTimelineVersion
        return try jsonString(row)
    }

    private func agentApplyMulticamEdit(_ body: () throws -> Project) throws -> Project {
        do {
            return try body()
        } catch {
            throw BottomLayerFailure.message("多机位编辑失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Semantic media search

    func searchMediaTool(_ arguments: JSONValue) async throws -> String {
        let query = (stringArgument("query", arguments) ?? stringArgument("q", arguments) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            throw BottomLayerFailure.message("search_media 需要 query（自然语言描述，例如「海浪 礁石 航拍」）。")
        }
        let topK = Int(try agentNumber("top_k", arguments) ?? 8)
        let assets = bottomLayerAssets()
        guard !assets.isEmpty else {
            throw BottomLayerFailure.message("素材池为空：先导入或索引素材。")
        }
        let matches: [MediaLibraryMatch]
        do {
            matches = try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                return try service.search(query: query, topK: max(1, min(topK, 20)))
            }.value
        } catch {
            let hint = "请先在能力中心或调用 index_media_library 执行素材索引。"
            throw BottomLayerFailure.message("语义搜索失败：\(error.localizedDescription)。\(hint)")
        }
        let sequence = try? agentSequence()
        let rows: [[String: Any]] = matches.map { match in
            let assetID = match.asset ?? AssetID(rawValue: UUID(uuidString: match.assetID) ?? UUID())
            let clips = sequence?.tracks.flatMap(\.clips).filter { $0.assetID == assetID } ?? []
            return [
                "asset_id": assetID.description,
                "asset_name": match.displayName
                    ?? assetURLs[assetID]?.lastPathComponent
                    ?? match.assetID,
                "path": match.path as Any,
                "start_seconds": match.startSeconds,
                "end_seconds": match.endSeconds,
                "score": match.score,
                "scene_index": match.sceneIndex,
                "used_by_clips": clips.map { clip -> [String: Any] in
                    [
                        "clip_id": clip.id.description,
                        "start_seconds": EditTime.seconds(clip.destRange.start),
                        "end_seconds": EditTime.seconds(clip.destRange.end),
                        "source_in_seconds": EditTime.seconds(clip.sourceRange.start)
                    ]
                }
            ]
        }
        return try jsonString(["query": query, "matches": rows])
    }
}
