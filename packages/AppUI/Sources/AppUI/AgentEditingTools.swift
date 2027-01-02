import AppKit
import AVFoundation
import AutoEdit
import CoreImage
import EditTools
import Foundation
import RenderPipeline
import TimelineCore
// swiftlint:disable file_length

/// Dispatch for the workspace-aware editing tools that sit beside the
/// capability center: project management, inspection, history, layout,
/// skills and word-caption/effect helpers.
extension TimelineDemoModel {
    func callAgentEditingTool(_ tool: String, arguments: JSONValue) async -> Data {
        guard AppAgentEditingCatalog.toolNames.contains(tool) else {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(
                    succeeded: true,
                    text: "未知编辑工具：\(tool)",
                    isError: true
                )
            )
        }
        do {
            let text: String
            if tool.hasPrefix("inspect_") || tool.hasPrefix("get_") || tool == "capture_frame"
                || tool == "read_skill" || tool == "list_effect_presets" || tool == "search_media"
                || tool == "organize_media" || tool == "export_project_package"
                || tool == "import_project_package" {
                text = try await agentEditingReadTool(tool, arguments: arguments)
            } else {
                text = try await agentEditingWriteTool(tool, arguments: arguments)
            }
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: text, isError: false)
            )
        } catch let failure as BottomLayerFailure {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: failure.text, isError: true)
            )
        } catch let error as TimelineEditError {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: error.localizedDescription, isError: true)
            )
        } catch {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(
                    succeeded: true,
                    text: "工具执行失败：\(error.localizedDescription)",
                    isError: true
                )
            )
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func agentEditingReadTool(
        _ tool: String,
        arguments: JSONValue
    ) async throws -> String {
        switch tool {
        case "inspect_timeline": return try inspectTimelineTool()
        case "inspect_media": return try inspectMediaTool(arguments)
        case "inspect_color": return try await inspectColorTool(arguments)
        case "capture_frame": return try await captureFrameTool(arguments)
        case "read_skill": return try readSkillTool(arguments)
        case "list_effect_presets": return try listEffectPresetsTool(arguments)
        case "get_multicam": return try getMulticamTool(arguments)
        case "search_media": return try await searchMediaTool(arguments)
        case "organize_media": return try await organizeMediaTool(arguments)
        case "export_project_package": return try await exportProjectPackageTool(arguments)
        case "import_project_package": return try await importProjectPackageTool(arguments)
        default: throw BottomLayerFailure.message("未知读取工具：\(tool)")
        }
    }
// swiftlint:disable:next cyclomatic_complexity
    private func agentEditingWriteTool(
        _ tool: String,
        arguments: JSONValue
    ) async throws -> String {
        switch tool {
        case "manage_project": return try await manageProjectTool(arguments)
        case "move_clips": return try moveClipsTool(arguments)
        case "remove_clips": return try removeClipsTool(arguments)
        case "add_clips": return try addClipsTool(arguments)
        case "swap_clip_media": return try swapClipMediaTool(arguments)
        case "copy_clip_settings": return try copyClipSettingsTool(arguments)
        case "undo_timeline": return try undoRedoTool(arguments, undo: true)
        case "redo_timeline": return try undoRedoTool(arguments, undo: false)
        case "apply_layout": return try applyLayoutTool(arguments)
        case "sync_clips": return try syncClipsTool(arguments)
        case "manage_clip_links": return try manageClipLinksTool(arguments)
        case "add_lottie_overlay": return try await addLottieOverlayTool(arguments)
        case "add_word_captions": return try await addWordCaptionsTool(arguments)
        case "apply_effect_preset": return try applyEffectPresetTool(arguments)
        case "manage_skills": return try manageSkillsTool(arguments)
        case "manage_multicam": return try manageMulticamTool(arguments)
        case "change_cam": return try changeCamTool(arguments)
        default: throw BottomLayerFailure.message("未知可写工具：\(tool)")
        }
    }

    // MARK: Shared project helpers

    func agentSequence() throws -> Sequence {
        guard let sequence = project.sequences.first(where: { $0.id == sequenceID }) else {
            throw BottomLayerFailure.message("没有当前序列。")
        }
        return sequence
    }

    func replacingSequenceInProject(_ updated: Sequence) throws -> Project {
        guard let index = project.sequences.firstIndex(where: { $0.id == updated.id }) else {
            throw BottomLayerFailure.message("序列不存在。")
        }
        var sequences = project.sequences
        sequences[index] = updated
        do {
            return try Project(
                schemaVersion: project.schemaVersion,
                frameRate: project.frameRate,
                sequences: sequences
            )
        } catch {
            throw BottomLayerFailure.message("时间线校验失败：\(error.localizedDescription)")
        }
    }

    func rebuildingTrack(
        _ trackID: TrackID,
        clips: [Clip],
        in sequence: Sequence
    ) throws -> Sequence {
        guard let index = sequence.tracks.firstIndex(where: { $0.id == trackID }) else {
            throw BottomLayerFailure.message("轨道不存在：\(trackID.description)")
        }
        let old = sequence.tracks[index]
        do {
            let newTrack = try Track(
                id: old.id,
                kind: old.kind,
                name: old.name,
                isMuted: old.isMuted,
                isHidden: old.isHidden,
                isLocked: old.isLocked,
                clips: clips.sorted { $0.destRange.start < $1.destRange.start }
            )
            var tracks = sequence.tracks
            tracks[index] = newTrack
            return try Sequence(
                id: sequence.id,
                name: sequence.name,
                frameRate: sequence.frameRate,
                tracks: tracks,
                markers: sequence.markers
            )
        } catch {
            throw BottomLayerFailure.message("轨道片段冲突或越界：\(error.localizedDescription)")
        }
    }

    func rebuiltClip(
        _ clip: Clip,
        destRange: TimeRange? = nil,
        assetID: AssetID? = nil,
        sourceRange: TimeRange? = nil,
        sourceKind: ClipSourceKind? = nil,
        text: ClipText? = nil,
        transform: ClipTransform? = nil,
        animation: ClipAnimation? = nil,
        color: ClipColorGrade? = nil,
        lut: ClipLUT?? = nil,
        chromaKey: ClipChromaKey?? = nil,
        secondaryGrade: ClipSecondaryGrade?? = nil,
        masks: [ClipMask]? = nil,
        effects: [ClipEffect]? = nil,
        linkGroupID: UUID?? = nil
    ) throws -> Clip {
        let nextLut: ClipLUT?
        if let lut { nextLut = lut } else { nextLut = clip.lut }
        let nextChroma: ClipChromaKey?
        if let chromaKey { nextChroma = chromaKey } else { nextChroma = clip.chromaKey }
        let nextSecondary: ClipSecondaryGrade?
        if let secondaryGrade { nextSecondary = secondaryGrade } else { nextSecondary = clip.secondaryGrade }
        let nextLink: UUID?
        if let linkGroupID { nextLink = linkGroupID } else { nextLink = clip.linkGroupID }
        do {
            return try Clip(
                id: clip.id,
                assetID: assetID ?? clip.assetID,
                sourceKind: sourceKind ?? clip.sourceKind,
                text: text ?? clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: sourceRange ?? clip.sourceRange,
                destRange: destRange ?? clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: transform ?? clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: animation ?? clip.animation,
                audio: clip.audio,
                color: color ?? clip.color,
                lut: nextLut,
                chromaKey: nextChroma,
                secondaryGrade: nextSecondary,
                masks: masks ?? clip.masks,
                effects: effects ?? clip.effects,
                linkGroupID: nextLink
            )
        } catch {
            throw BottomLayerFailure.message("片段校验失败：\(error.localizedDescription)")
        }
    }

    func agentTime(_ seconds: Double, name: String) throws -> RationalTime {
        guard seconds.isFinite, seconds >= 0, let value = EditTime.time(seconds: seconds) else {
            throw BottomLayerFailure.message("\(name) 必须是非负秒数，收到 \(seconds)。")
        }
        return value
    }

    // MARK: inspect_timeline
// swiftlint:disable:next function_body_length
    private func inspectTimelineTool() throws -> String {
        var sequenceRows: [[String: Any]] = []
        for sequence in project.sequences {
            var trackRows: [[String: Any]] = []
            for track in sequence.tracks {
                let clips: [[String: Any]] = track.clips.map { clip in
                    var row: [String: Any] = [
                        "clip_id": clip.id.description,
                        "asset_id": clip.assetID.description,
                        "asset_name": assetURLs[clip.assetID]?.lastPathComponent ?? "（未解析/文字）",
                        "kind": clip.sourceKind.rawValue,
                        "start": EditTime.seconds(clip.destRange.start),
                        "end": EditTime.seconds(clip.destRange.end),
                        "duration": EditTime.seconds(clip.destRange.duration),
                        "source_in": EditTime.seconds(clip.sourceRange.start),
                        "source_out": EditTime.seconds(clip.sourceRange.end),
                        "speed": Double(clip.speed.num) / Double(clip.speed.den),
                        "selected": clip.id == selectedClipID,
                        "audio_mode": clip.audioMode.rawValue,
                        "effect_kinds": clip.effects.map(\.kind.rawValue),
                        "mask_count": clip.masks.count,
                        "has_animation": clip.animation != nil,
                        "has_lut": clip.lut != nil,
                        "has_secondary_grade": clip.secondaryGrade != nil,
                        "has_chroma_key": clip.chromaKey != nil
                    ]
                    row["transform"] = [
                        "position_x": clip.transform.positionX,
                        "position_y": clip.transform.positionY,
                        "scale": clip.transform.scale,
                        "rotation_degrees": clip.transform.rotationDegrees,
                        "opacity": clip.transform.opacity
                    ]
                    row["color"] = [
                        "exposure": clip.color.exposure,
                        "contrast": clip.color.contrast,
                        "saturation": clip.color.saturation,
                        "temperature": clip.color.temperature,
                        "tint": clip.color.tint
                    ]
                    if let text = clip.text {
                        row["text"] = [
                            "content": text.content,
                            "font": text.fontName ?? "系统默认",
                            "font_size": text.fontSize,
                            "alignment": text.alignment.rawValue,
                            "vertical_alignment": text.verticalAlignment.rawValue,
                            "color": [
                                "r": text.color.red, "g": text.color.green, "b": text.color.blue
                            ],
                            "has_background": text.backgroundColor != nil,
                            "background_opacity": text.backgroundOpacity,
                            "has_gradient": text.gradientEndColor != nil,
                            "has_shadow": text.shadowOpacity > 0,
                            "max_width_fraction": text.maxWidthFraction as Any,
                            "max_height_fraction": text.maxHeightFraction as Any
                        ]
                    }
                    if let group = clip.linkGroupID {
                        row["link_group"] = group.uuidString
                    }
                    if let animation = clip.animation {
                        row["animation_tracks"] = animation.tracks.map { $0.property.rawValue }
                    }
                    if let lut = clip.lut {
                        row["lut"] = [
                            "path": lut.path, "grid_size": lut.gridSize,
                            "strength": lut.strength
                        ]
                    }
                    if let grade = clip.secondaryGrade {
                        row["secondary_grade"] = [
                            "hue_center": grade.hueCenter, "hue_width": grade.hueWidth,
                            "invert": grade.invert
                        ]
                    }
                    return row
                }
                trackRows.append([
                    "track_id": track.id.description,
                    "kind": track.kind.rawValue,
                    "name": track.name,
                    "muted": track.isMuted,
                    "hidden": track.isHidden,
                    "locked": track.isLocked,
                    "clips": clips
                ])
            }
            sequenceRows.append([
                "sequence_id": sequence.id.description,
                "name": sequence.name,
                "active": sequence.id == sequenceID,
                "frame_rate": EditTime.seconds(project.frameRate),
                "tracks": trackRows
            ])
        }
        return try jsonString([
            "project_name": projectURL?.lastPathComponent ?? "未另存工程",
            "project_path": projectURL?.path as Any,
            "timeline_version": bridgeTimelineVersion,
            "frame_rate": EditTime.seconds(project.frameRate),
            "render_width": (renderWidth ?? 1920) as Any,
            "render_height": (renderHeight ?? 1080) as Any,
            "active_sequence_id": sequenceID.description,
            "selected_clip_id": selectedClipID?.description as Any,
            "playhead_seconds": editTime,
            "sequences": sequenceRows
        ])
    }

    // MARK: inspect_media

    private func inspectMediaTool(_ arguments: JSONValue) throws -> String {
        let wanted = stringArgument("asset_id", arguments)
        var rows: [[String: Any]] = []
        for (id, url) in assetURLs.sorted(by: { $0.value.lastPathComponent < $1.value.lastPathComponent }) {
            if let wanted, wanted != id.description { continue }
            let references = project.sequences.flatMap(\.tracks).flatMap(\.clips)
                .filter { $0.assetID == id }
                .map { ["clip_id": $0.id.description, "sequence_id": sequenceID.description] }
            rows.append([
                "asset_id": id.description,
                "name": url.lastPathComponent,
                "path": url.path,
                "kind": (assetKinds[id] ?? .video).rawValue,
                "duration": assetDurations[id].map { EditTime.seconds($0) } as Any,
                "used_by_clips": references.count,
                "references": references
            ])
        }
        guard let wanted else { return try jsonString(["assets": rows]) }
        guard let row = rows.first else {
            throw BottomLayerFailure.message("工程里没有 asset_id=\(wanted) 的素材。")
        }
        return try jsonString(row)
    }

    // MARK: inspect_color / capture_frame

    private func inspectColorTool(_ arguments: JSONValue) async throws -> String {
        let sequence = try agentSequence()
        let clip = resolvedInspectedClip(arguments, in: sequence)
        let time = try inspectedTime(arguments, clip: clip)
        let plan = try CompositionPlan.make(sequence: sequence, in: project)
        let settings = try RenderSettings(width: 480, height: 270, frameRate: project.frameRate)
        let pixelBuffer = try await FrameSampler().bgraFrame(
            plan: plan, assets: assetURLs, settings: settings, at: time
        )
        let stats = pixelStatistics(pixelBuffer)
        var payload: [String: Any] = [
            "time_seconds": EditTime.seconds(time),
            "measurement": "frame average in 8-bit sRGB-ish BGRA; luma from Rec.709 weights",
            "average_rgb": stats.rgb,
            "average_luma": stats.luma,
            "saturation_estimate": stats.saturation,
            "color_cast_rg_bg": stats.cast,
            "clipped_highlights_percent": stats.highlights,
            "clipped_shadows_percent": stats.shadows
        ]
        if let clip {
            payload["clip_id"] = clip.id.description
            payload["clip_name"] = assetURLs[clip.assetID]?.lastPathComponent ?? "文字/生成片段"
            payload["color"] = [
                "exposure": clip.color.exposure, "contrast": clip.color.contrast,
                "saturation": clip.color.saturation, "temperature": clip.color.temperature,
                "tint": clip.color.tint
            ]
            payload["lut"] = clip.lut.map {
                ["path": $0.path, "grid_size": $0.gridSize, "strength": $0.strength]
            } as Any
            payload["has_secondary_grade"] = clip.secondaryGrade != nil
            payload["has_chroma_key"] = clip.chromaKey != nil
            payload["mask_count"] = clip.masks.count
            payload["effects"] = clip.effects.map {
                ["kind": $0.kind.rawValue, "amount": $0.amount,
                 "intensity": $0.intensity, "angle": $0.angle, "seed": $0.seed]
            }
        }
        return try jsonString(payload)
    }

    private func captureFrameTool(_ arguments: JSONValue) async throws -> String {
        let sequence = try agentSequence()
        let clip = resolvedInspectedClip(arguments, in: sequence)
        let time = try inspectedTime(arguments, clip: clip)
        let plan = try CompositionPlan.make(sequence: sequence, in: project)
        let width = min(max(intArgument("width", arguments) ?? renderWidth ?? 1280, 160), 3840)
        let height = Int(Double(width) * Double(renderHeight ?? 9) / Double(renderWidth ?? 16))
        let settings = try RenderSettings(
            width: max(2, width - width % 2),
            height: max(2, height - height % 2),
            frameRate: project.frameRate
        )
        let buffer = try await FrameSampler().bgraFrame(
            plan: plan, assets: assetURLs, settings: settings, at: time
        )
        let image = CIImage(cvPixelBuffer: buffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(image, from: image.extent) else {
            throw BottomLayerFailure.message("渲染帧无法转换为图片。")
        }
        let destination: URL
        if let raw = stringArgument("output_path", arguments), !raw.isEmpty {
            destination = try outputURL(required: "output_path", arguments: arguments)
        } else {
            let frames = bottomLayerRoot().appendingPathComponent("frames", isDirectory: true)
            try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
            let label = String(format: "%.2f", EditTime.seconds(time)).replacingOccurrences(of: ".", with: "_")
            destination = frames.appendingPathComponent("frame-\(label)s.png")
        }
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        guard let png = bitmap.representation(
            using: NSBitmapImageRep.FileType.png,
            properties: [:]
        ) else {
            throw BottomLayerFailure.message("PNG 编码失败。")
        }
        try png.write(to: destination, options: Data.WritingOptions.atomic)
        return try jsonString([
            "output_path": destination.path,
            "width": settings.width,
            "height": settings.height,
            "time_seconds": EditTime.seconds(time),
            "clip_id": clip?.id.description as Any
        ])
    }

    private func resolvedInspectedClip(_ arguments: JSONValue, in sequence: Sequence) -> Clip? {
        if let wanted = stringArgument("clip_id", arguments), !wanted.isEmpty {
            return sequence.tracks.flatMap(\.clips).first { $0.id.description == wanted }
        }
        if let selected = selectedClipID {
            return sequence.tracks.flatMap(\.clips).first { $0.id == selected }
        }
        return nil
    }

    private func inspectedTime(_ arguments: JSONValue, clip: Clip?) throws -> RationalTime {
        if let seconds = doubleArgument("time_seconds", arguments) {
            return try agentTime(seconds, name: "time_seconds")
        }
        if let clip {
            let start = EditTime.seconds(clip.destRange.start)
            let end = EditTime.seconds(clip.destRange.end)
            return try agentTime((start + end) / 2, name: "time_seconds")
        }
        return try agentTime(editTime, name: "playhead_seconds")
    }

// swiftlint:disable large_tuple
    private func pixelStatistics(
        _ buffer: CVPixelBuffer
    ) -> (rgb: [Double], luma: Double, saturation: Double, cast: [Double], highlights: Double, shadows: Double) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else {
            return ([0, 0, 0], 0, 0, [0, 0], 0, 0)
        }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var sumR = 0.0, sumG = 0.0, sumB = 0.0
        var sumLuma = 0.0, sumSat = 0.0
        var high = 0.0, low = 0.0, count = 0.0
// swiftlint:disable:next identifier_name
        for y in Swift.stride(from: 0, to: height, by: 3) {
            let row = base.advanced(by: y * stride)
// swiftlint:disable:next identifier_name
            for x in Swift.stride(from: 0, to: width, by: 3) {
                let pixel = row.advanced(by: x * 4)
// swiftlint:disable:next identifier_name
                let b = Double(pixel[0]), g = Double(pixel[1]), r = Double(pixel[2])
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let maximum = Swift.max(r, g, b), minimum = Swift.min(r, g, b)
                sumR += r; sumG += g; sumB += b
                sumLuma += luma
                sumSat += (maximum - minimum) / (maximum + 1)
                if luma >= 250 { high += 1 }
                if luma <= 5 { low += 1 }
                count += 1
            }
        }
        guard count > 0 else { return ([0, 0, 0], 0, 0, [0, 0], 0, 0) }
        let avgR = sumR / count, avgG = sumG / count, avgB = sumB / count
        return (
            rgb: [avgR.rounded(), avgG.rounded(), avgB.rounded()],
            luma: (sumLuma / count).rounded(),
            saturation: (sumSat / count).rounded(),
            cast: [(avgR - avgG).rounded(), (avgB - avgG).rounded()],
            highlights: (high / count * 100).rounded(),
            shadows: (low / count * 100).rounded()
        )
    }
// swiftlint:enable large_tuple

    // MARK: manage_project / skills
// swiftlint:disable:next cyclomatic_complexity function_body_length
    private func manageProjectTool(_ arguments: JSONValue) async throws -> String {
        guard let action = stringArgument("action", arguments) else {
            throw BottomLayerFailure.message("manage_project 需要 action。")
        }
        switch action {
        case "list_sequences":
            let rows: [[String: Any]] = project.sequences.map { sequence in
                let clips = sequence.tracks.flatMap(\.clips)
                let duration = clips.map(\.destRange.end).max() ?? .zero
                return [
                    "sequence_id": sequence.id.description,
                    "name": sequence.name,
                    "active": sequence.id == sequenceID,
                    "track_count": sequence.tracks.count,
                    "clip_count": clips.count,
                    "duration": EditTime.seconds(duration)
                ]
            }
            return try jsonString(["sequences": rows, "active_sequence_id": sequenceID.description])

        case "select_sequence":
            guard let raw = stringArgument("sequence_id", arguments),
                  let target = project.sequences.first(where: { $0.id.description == raw }) else {
                throw BottomLayerFailure.message("sequence_id 不存在。")
            }
            sequenceStack.removeAll()
            activate(target)
            rebuildPreview()
            return try jsonString([
                "sequence_id": target.id.description,
                "name": target.name,
                "message": "已切换当前序列，未修改时间线内容。"
            ])

        case "create_sequence":
            let expected = try requiredExpectedVersion(arguments)
            try requireBottomLayerVersion(expected)
            let name = (stringArgument("name", arguments) ?? "新序列")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let serial = project.sequences.count + 1
            let newSequence = try Sequence(name: name.isEmpty ? "序列 \(serial)" : name)
            var newProject = project
            do {
                newProject = try project.addingSequence(newSequence)
            } catch {
                throw BottomLayerFailure.message("创建序列失败：\(error.localizedDescription)")
            }
            sequenceStack.removeAll()
            sequenceID = newSequence.id
            commitBottomLayerEdit(project: newProject)
            return try jsonString([
                "sequence_id": newSequence.id.description,
                "name": newSequence.name,
                "timeline_version": bridgeTimelineVersion,
                "message": "已创建并切换到新序列。"
            ])

        case "duplicate_sequence":
            let expected = try requiredExpectedVersion(arguments)
            try requireBottomLayerVersion(expected)
            let sourceRaw = stringArgument("source_sequence_id", arguments)
            guard let source = project.sequences.first(where: {
                sourceRaw == nil || $0.id.description == sourceRaw
            }) else {
                throw BottomLayerFailure.message("source_sequence_id 不存在。")
            }
            let copy = try duplicateSequence(source, name: stringArgument("name", arguments))
            sequenceStack.removeAll()
            sequenceID = copy.id
            commitBottomLayerEdit(project: try project.addingSequence(copy))
            return try jsonString([
                "sequence_id": copy.id.description,
                "name": copy.name,
                "source_sequence_id": source.id.description,
                "timeline_version": bridgeTimelineVersion
            ])

        case "delete_sequence":
            let expected = try requiredExpectedVersion(arguments)
            try requireBottomLayerVersion(expected)
            guard let raw = stringArgument("sequence_id", arguments),
                  let target = project.sequences.first(where: { $0.id.description == raw }) else {
                throw BottomLayerFailure.message("sequence_id 不存在。")
            }
            guard project.sequences.count > 1 else {
                throw BottomLayerFailure.message("工程至少需要保留一个序列。")
            }
            let remaining = project.sequences.filter { $0.id != target.id }
            let newProject: Project
            do {
                newProject = try Project(
                    schemaVersion: project.schemaVersion,
                    frameRate: project.frameRate,
                    sequences: remaining
                )
            } catch {
                throw BottomLayerFailure.message("删除序列失败：\(error.localizedDescription)")
            }
            sequenceStack.removeAll()
            if sequenceID == target.id {
                sequenceID = remaining[0].id
            }
            commitBottomLayerEdit(project: newProject)
            return try jsonString([
                "deleted_sequence_id": target.id.description,
                "active_sequence_id": sequenceID.description,
                "timeline_version": bridgeTimelineVersion
            ])

        case "import_media":
            let expected = try requiredExpectedVersion(arguments)
            try requireBottomLayerVersion(expected)
            return try await importMediaTool(arguments)

        case "set_frame_rate":
            let expected = try requiredExpectedVersion(arguments)
            try requireBottomLayerVersion(expected)
            guard let fps = doubleArgument("fps", arguments), fps.isFinite, (1...240).contains(fps),
                  let rate = EditTime.time(seconds: fps) else {
                throw BottomLayerFailure.message("fps 必须在 1 到 240 之间。")
            }
            let newProject: Project
            do {
                newProject = try Project(
                    schemaVersion: project.schemaVersion,
                    frameRate: rate,
                    sequences: project.sequences
                )
            } catch {
                throw BottomLayerFailure.message("帧率设置失败：\(error.localizedDescription)")
            }
            commitBottomLayerEdit(project: newProject)
            return try jsonString(["frame_rate": fps, "timeline_version": bridgeTimelineVersion])

        case "set_resolution":
            guard let width = intArgument("width", arguments),
                  let height = intArgument("height", arguments),
                  (128...7680).contains(width), (128...7680).contains(height),
                  width % 2 == 0, height % 2 == 0 else {
                throw BottomLayerFailure.message("width/height 必须是 128–7680 的偶数。")
            }
            renderWidth = width
            renderHeight = height
            persistBridgeEdit()
            return try jsonString([
                "render_width": width,
                "render_height": height,
                "message": "已设置项目导出画幅并保存；时间线版本不变。"
            ])

        default:
            throw BottomLayerFailure.message("manage_project 不支持 action=\(action)。")
        }
    }

    private func duplicateSequence(_ source: Sequence, name: String?) throws -> Sequence {
        var groupMap: [UUID: UUID] = [:]
        var tracks: [Track] = []
        for track in source.tracks {
            let clips: [Clip] = try track.clips.map { clip in
                let newGroup: UUID?
                if let old = clip.linkGroupID {
                    if let mapped = groupMap[old] { newGroup = mapped } else {
                        let fresh = UUID(); groupMap[old] = fresh; newGroup = fresh
                    }
                } else { newGroup = nil }
                return try Clip(
                    id: ClipID(), assetID: clip.assetID, sourceKind: clip.sourceKind,
                    text: clip.text, nestedSequenceID: clip.nestedSequenceID,
                    sourceRange: clip.sourceRange, destRange: clip.destRange,
                    audioMode: clip.audioMode, speed: clip.speed, transform: clip.transform,
                    blendMode: clip.blendMode, transitionOut: clip.transitionOut,
                    animation: clip.animation, audio: clip.audio, color: clip.color,
                    lut: clip.lut, chromaKey: clip.chromaKey,
                    secondaryGrade: clip.secondaryGrade, masks: clip.masks,
                    effects: clip.effects, linkGroupID: newGroup
                )
            }
            tracks.append(try Track(kind: track.kind, name: track.name, clips: clips))
        }
        let title = (name ?? "\(source.name) 副本").trimmingCharacters(in: .whitespacesAndNewlines)
        return try Sequence(name: title.isEmpty ? "\(source.name) 副本" : title, tracks: tracks)
    }

    private func readSkillTool(_ arguments: JSONValue) throws -> String {
        guard let name = stringArgument("name", arguments), !name.isEmpty else {
            throw BottomLayerFailure.message("read_skill 需要 name。")
        }
        do {
            let skill = try SkillLibrary.read(name: name)
            return try jsonString([
                "name": skill.name, "description": skill.description,
                "body": skill.body, "path": skill.path, "builtin": skill.builtin
            ])
        } catch {
            throw BottomLayerFailure.message(error.localizedDescription)
        }
    }

    private func manageSkillsTool(_ arguments: JSONValue) throws -> String {
        guard let action = stringArgument("action", arguments) else {
            throw BottomLayerFailure.message("manage_skills 需要 action。")
        }
        do {
            switch action {
            case "list":
                let rows: [[String: Any]] = SkillLibrary.list().map {
                    ["name": $0.name, "description": $0.description,
                     "builtin": $0.builtin, "path": $0.path]
                }
                return try jsonString(["skills": rows, "root": SkillLibrary.defaultRoot().path])
            case "read":
                return try readSkillTool(arguments)
            case "save":
                guard let name = stringArgument("name", arguments),
                      let description = stringArgument("description", arguments),
                      let body = stringArgument("body", arguments) else {
                    throw BottomLayerFailure.message("save 需要 name、description、body。")
                }
                let skill = try SkillLibrary.save(name: name, description: description, body: body)
                return try jsonString([
                    "name": skill.name, "description": skill.description,
                    "path": skill.path, "message": "已保存；Harness 会自动发现新技能。"
                ])
            case "delete":
                guard let name = stringArgument("name", arguments) else {
                    throw BottomLayerFailure.message("delete 需要 name。")
                }
                try SkillLibrary.delete(name: name)
                return try jsonString(["deleted": name])
            default:
                throw BottomLayerFailure.message("manage_skills 不支持 action=\(action)。")
            }
        } catch let failure as BottomLayerFailure {
            throw failure
        } catch {
            throw BottomLayerFailure.message(error.localizedDescription)
        }
    }
}
// swiftlint:enable file_length
