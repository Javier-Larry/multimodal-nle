import AVFoundation
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// History, layout, sync and link-group tools. All mutations commit through a
/// single undo entry; history tools rewind the same undo/redo stacks the UI uses.
extension TimelineDemoModel {
    // MARK: undo_timeline / redo_timeline

    func undoRedoTool(_ arguments: JSONValue, undo: Bool) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        let steps = intArgument("steps", arguments) ?? 1
        guard (1...20).contains(steps) else {
            throw BottomLayerFailure.message("steps 必须在 1 到 20 之间。")
        }
        let sourceCount = undo ? undoStack.count : redoStack.count
        guard sourceCount >= steps else {
            throw BottomLayerFailure.message(
                "只能\(undo ? "撤销" : "重做") \(sourceCount) 步，收到 steps=\(steps)；未做任何修改。"
            )
        }
        for _ in 0..<steps {
            let snapshot: Snapshot
            if undo {
                guard let last = undoStack.popLast() else { break }
                redoStack.append(Snapshot(project: project, selectedClipID: selectedClipID))
                snapshot = last
            } else {
                guard let last = redoStack.popLast() else { break }
                undoStack.append(Snapshot(project: project, selectedClipID: selectedClipID))
                snapshot = last
            }
            project = snapshot.project
            selectedClipID = snapshot.selectedClipID.flatMap { id in
                project.sequences.flatMap(\.tracks).flatMap(\.clips).first { $0.id == id }?.id
            }
        }
        bridgeTimelineVersion += 1
        syncHistoryAvailability()
        if let target = project.sequences.first(where: { $0.id == sequenceID })
            ?? project.sequences.first {
            if target.id != sequenceID { sequenceStack.removeAll() }
            activate(target)
        }
        rebuildPreview()
        persistBridgeEdit()
        return try jsonString([
            "steps": steps,
            "action": undo ? "undo" : "redo",
            "timeline_version": bridgeTimelineVersion,
            "remaining_undo": undoStack.count,
            "remaining_redo": redoStack.count
        ])
    }

    // MARK: apply_layout

// swiftlint:disable:next cyclomatic_complexity function_body_length
    func applyLayoutTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        guard let preset = stringArgument("preset", arguments) else {
            throw BottomLayerFailure.message("apply_layout 需要 preset。")
        }
        let gap = try agentNumber("gap", arguments) ?? 0.02
        guard gap.isFinite, (0...0.5).contains(gap) else {
            throw BottomLayerFailure.message("gap 必须在 0 到 0.5 之间。")
        }
        let ids = try agentRequestedClipIDs(arguments)
        let locations = try agentTrackingClipLocations(ids, in: try agentSequence())
        for location in locations {
            if let track = try agentSequence().tracks.first(where: { $0.id == location.trackID }),
               track.isLocked {
                throw BottomLayerFailure.message("轨道「\(track.name)」已锁定。")
            }
        }
        let half = (1 - gap) / 2
        let quarter = 0.25 + gap / 4
        var transforms: [(ClipID, ClipTransform)] = []
        switch preset {
        case "split_vertical":
            guard locations.count == 2 else {
                throw BottomLayerFailure.message("split_vertical 需要正好 2 个片段。")
            }
            transforms = locations.enumerated().map { index, location in
                (location.clip.id, agentPlaced(location.clip, x: index == 0 ? -quarter : quarter, y: 0, scale: half))
            }
        case "split_horizontal":
            guard locations.count == 2 else {
                throw BottomLayerFailure.message("split_horizontal 需要正好 2 个片段。")
            }
            transforms = locations.enumerated().map { index, location in
                (location.clip.id, agentPlaced(location.clip, x: 0, y: index == 0 ? -quarter : quarter, scale: half))
            }
        case "pip_bottom_right", "pip_top_right":
            guard (1...2).contains(locations.count) else {
                throw BottomLayerFailure.message("\(preset) 需要 1 个叠加片段，或 [底片, 叠加片段] 两个片段。")
            }
            let pipClip = locations.last?.clip
            let topY = preset == "pip_top_right"
            if locations.count == 2, let base = locations.first?.clip, let pipClip {
                transforms.append((base.id, agentPlaced(base, x: 0, y: 0, scale: 1)))
                transforms.append((pipClip.id, agentPlaced(pipClip, x: 0.31, y: topY ? -0.31 : 0.31, scale: 0.32)))
            } else if let pipClip {
                transforms.append((pipClip.id, agentPlaced(pipClip, x: 0.31, y: topY ? -0.31 : 0.31, scale: 0.32)))
            }
        case "grid_2x2":
            guard (1...4).contains(locations.count) else {
                throw BottomLayerFailure.message("grid_2x2 需要 1 到 4 个片段。")
            }
            let slots: [(Double, Double)] = [
                (-quarter, -quarter), (quarter, -quarter),
                (-quarter, quarter), (quarter, quarter)
            ]
            transforms = locations.enumerated().map { index, location in
                let slot = slots[index]
                return (location.clip.id, agentPlaced(location.clip, x: slot.0, y: slot.1, scale: half))
            }
        default:
            throw BottomLayerFailure.message(
                "preset 不支持：\(preset)。可选 split_vertical / split_horizontal / pip_bottom_right / pip_top_right / grid_2x2。"
            )
        }
        var working = project
        do {
            for item in transforms {
                working = try working.settingClipTransform(item.0, transform: item.1)
            }
        } catch {
            throw BottomLayerFailure.message("布局失败：\(error.localizedDescription)")
        }
        _ = commitBottomLayerEdit(project: working)
        return try jsonString([
            "preset": preset,
            "gap": gap,
            "laid_out_clip_ids": transforms.map { $0.0.description },
            "timeline_version": bridgeTimelineVersion
        ])
    }

// swiftlint:disable:next identifier_name
    private func agentPlaced(_ clip: Clip, x: Double, y: Double, scale: Double) -> ClipTransform {
        let old = clip.transform
        return ClipTransform(
            positionX: x,
            positionY: y,
            scale: scale,
            rotationDegrees: old.rotationDegrees,
            opacity: old.opacity
        )
    }

    // MARK: sync_clips

// swiftlint:disable:next cyclomatic_complexity function_body_length
    func syncClipsTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        let sequence = try agentSequence()
        guard let rawReference = stringArgument("reference_clip_id", arguments),
              let referenceUUID = UUID(uuidString: rawReference) else {
            throw BottomLayerFailure.message("sync_clips 需要 reference_clip_id。")
        }
        let referenceID = ClipID(rawValue: referenceUUID)
        guard let reference = agentClipLocation(referenceID, in: sequence)?.clip else {
            throw BottomLayerFailure.message("reference_clip_id 不存在。")
        }
        let align = stringArgument("align", arguments) ?? "start"
        guard ["start", "end", "center", "source_start"].contains(align) else {
            throw BottomLayerFailure.message("align 不支持：\(align)。")
        }
        let ids = try agentRequestedClipIDs(arguments).filter { $0 != referenceID }
        let locations = try agentTrackingClipLocations(ids, in: sequence)
        let link = agentBool("link", arguments) ?? false
        let movingIDs = Set(ids + [referenceID])
        for track in sequence.tracks where track.clips.contains(where: { movingIDs.contains($0.id) }) {
            guard !track.isLocked else {
                throw BottomLayerFailure.message("轨道「\(track.name)」已锁定。")
            }
        }
        var placements: [(TrackID, Clip)] = []
        var offsets: [[String: Any]] = []
        for location in locations {
            let target = location.clip
            let delta: RationalTime
            switch align {
            case "start":
                delta = try agentDelta(from: target.destRange.start, to: reference.destRange.start)
            case "end":
                delta = try agentDelta(from: target.destRange.end, to: reference.destRange.end)
            case "source_start":
                delta = try agentDelta(from: target.sourceRange.start, to: reference.sourceRange.start)
            default:
                let refMid = (EditTime.seconds(reference.destRange.start) + EditTime.seconds(reference.destRange.end)) / 2
                let targetMid = (EditTime.seconds(target.destRange.start) + EditTime.seconds(target.destRange.end)) / 2
                guard let rational = EditTime.time(seconds: refMid - targetMid) else {
                    throw BottomLayerFailure.message("中点对齐时间无效。")
                }
                delta = rational
            }
            let shifted = try agentShift(target.destRange, by: delta)
            guard shifted.start >= .zero else {
                throw BottomLayerFailure.message("对齐后片段起点为负；未做任何修改。")
            }
            placements.append((location.trackID, try rebuiltClip(target, destRange: shifted)))
            offsets.append([
                "clip_id": target.id.description,
                "offset_seconds": EditTime.seconds(delta)
            ])
        }
        var working = sequence
        for track in sequence.tracks where track.clips.contains(where: { movingIDs.contains($0.id) }) {
            let remaining = track.clips.filter { !movingIDs.contains($0.id) }
            working = try rebuildingTrack(track.id, clips: remaining, in: working)
        }
        for placement in placements {
            guard let track = working.tracks.first(where: { $0.id == placement.0 }) else {
                throw BottomLayerFailure.message("目标轨道不存在。")
            }
            working = try rebuildingTrack(track.id, clips: track.clips + [placement.1], in: working)
        }
        if link {
            let group = reference.linkGroupID ?? UUID()
            for id in ids + [referenceID] {
                guard let track = working.tracks.first(where: { $0.clips.contains { $0.id == id } }),
                      let clip = track.clips.first(where: { $0.id == id }) else { continue }
                let next = try rebuiltClip(clip, linkGroupID: .some(group))
                working = try rebuildingTrack(
                    track.id,
                    clips: track.clips.map { $0.id == id ? next : $0 },
                    in: working
                )
            }
        }
        _ = commitBottomLayerEdit(project: try agentWithSequence(working))
        return try jsonString([
            "reference_clip_id": referenceID.description,
            "align": align,
            "offsets": offsets,
            "linked": link,
            "timeline_version": bridgeTimelineVersion
        ])
    }

    // MARK: manage_clip_links

// swiftlint:disable:next cyclomatic_complexity function_body_length
    func manageClipLinksTool(_ arguments: JSONValue) throws -> String {
        guard let action = stringArgument("action", arguments) else {
            throw BottomLayerFailure.message("manage_clip_links 需要 action。")
        }
        let sequence = try agentSequence()
        switch action {
        case "list":
            var names: [String: String] = [:]
            var groups: [String: [String]] = [:]
            for clip in sequence.tracks.flatMap(\.clips) {
                guard let group = clip.linkGroupID else { continue }
                groups[group.description, default: []].append(clip.id.description)
                if let url = assetURLs[clip.assetID] {
                    names[clip.id.description] = url.lastPathComponent
                }
            }
            let rows: [[String: Any]] = groups.map { group, ids in
                ["group_id": group, "clip_ids": ids, "names": ids.compactMap { names[$0] }]
            }.sorted { ($0["group_id"] as? String ?? "") < ($1["group_id"] as? String ?? "") }
            return try jsonString(["groups": rows])

        case "link":
            try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
            let ids = try agentRequestedClipIDs(arguments)
            guard ids.count >= 2 else {
                throw BottomLayerFailure.message("link 至少需要 2 个片段。")
            }
            _ = try agentTrackingClipLocations(ids, in: sequence)
            var working = project
            let group = UUID()
            do {
                for id in ids {
                    working = try working.settingClipLinkGroupID(id, to: group)
                }
            } catch {
                throw BottomLayerFailure.message("建立链接失败：\(error.localizedDescription)")
            }
            _ = commitBottomLayerEdit(project: working)
            return try jsonString([
                "group_id": group.description,
                "clip_ids": ids.map(\.description),
                "timeline_version": bridgeTimelineVersion
            ])

        case "unlink":
            try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
            var ids: [ClipID]
            if let rawGroup = stringArgument("group_id", arguments) {
                ids = sequence.tracks.flatMap(\.clips).filter {
                    $0.linkGroupID?.description == rawGroup
                }.map(\.id)
                guard !ids.isEmpty else {
                    throw BottomLayerFailure.message("group_id 不存在或该组没有片段。")
                }
            } else {
                ids = try agentRequestedClipIDs(arguments)
            }
            var working = project
            do {
                for id in ids {
                    working = try working.settingClipLinkGroupID(id, to: nil)
                }
            } catch {
                throw BottomLayerFailure.message("解除链接失败：\(error.localizedDescription)")
            }
            _ = commitBottomLayerEdit(project: working)
            return try jsonString([
                "unlinked_clip_ids": ids.map(\.description),
                "timeline_version": bridgeTimelineVersion
            ])

        default:
            throw BottomLayerFailure.message("manage_clip_links 不支持 action=\(action)。")
        }
    }
}
