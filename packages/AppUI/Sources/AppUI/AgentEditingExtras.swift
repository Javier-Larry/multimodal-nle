import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Effect presets, word-by-word captions and Lottie overlays. These tools write
/// through `commitBottomLayerEdit` so every edit is one undo step persisted
/// with the project, like the plain timeline tools.
extension TimelineDemoModel {
    func listEffectPresetsTool(_ arguments: JSONValue) throws -> String {
        let query = stringArgument("query", arguments)?.lowercased() ?? ""
        let presets = query.isEmpty
            ? EffectPresetLibrary.all()
            : EffectPresetLibrary.search(query)
        let rows: [[String: Any]] = presets.map { preset in
            [
                "preset_id": preset.id,
                "name": preset.name,
                "category": preset.category.rawValue,
                "category_name": preset.category.displayName,
                "effects": preset.effects.map(agentEffectDictionary)
            ]
        }
        return try jsonString(["presets": rows])
    }

    func applyEffectPresetTool(_ arguments: JSONValue) throws -> String {
        try requireBottomLayerVersion(try requiredExpectedVersion(arguments))
        guard let presetID = stringArgument("preset_id", arguments),
              let preset = EffectPresetLibrary.preset(id: presetID) else {
            throw BottomLayerFailure.message(
                "preset_id 不存在。先调用 list_effect_presets 查看可用预设。"
            )
        }
        let clipID = try agentOptionalClipID(arguments) ?? selectedClipID
        guard let clipID else {
            throw BottomLayerFailure.message("apply_effect_preset 需要 clip_id 或先选中一个片段。")
        }
        let sequence = try agentSequence()
        guard let location = agentClipLocation(clipID, in: sequence) else {
            throw BottomLayerFailure.message("clip_id 不存在。")
        }
        guard let track = sequence.tracks.first(where: { $0.id == location.trackID }) else {
            throw BottomLayerFailure.message("片段所在轨道不存在。")
        }
        guard !track.isLocked else {
            throw BottomLayerFailure.message("轨道「\(track.name)」已锁定。")
        }
        let mode = stringArgument("mode", arguments) ?? "replace"
        let effects: [ClipEffect]
        switch mode {
        case "replace":
            effects = preset.effects
        case "append":
            effects = location.clip.effects + preset.effects
        default:
            throw BottomLayerFailure.message("mode 只支持 replace / append。")
        }
        guard effects.count <= 16 else {
            throw BottomLayerFailure.message("特效总数最多 16 个。")
        }
        let working: Project
        do {
            working = try project.settingClipEffects(clipID, effects: effects)
        } catch {
            throw BottomLayerFailure.message("应用特效预设失败：\(error.localizedDescription)")
        }
        _ = commitBottomLayerEdit(project: working)
        return try jsonString([
            "preset_id": preset.id,
            "name": preset.name,
            "clip_id": clipID.description,
            "effect_count": effects.count,
            "timeline_version": bridgeTimelineVersion
        ])
    }

    private func agentEffectDictionary(_ effect: ClipEffect) -> [String: Any] {
        [
            "kind": effect.kind.rawValue,
            "amount": effect.amount,
            "intensity": effect.intensity,
            "angle": effect.angle,
            "seed": effect.seed
        ]
    }

    // MARK: word captions

// swiftlint:disable:next function_body_length
    func addWordCaptionsTool(_ arguments: JSONValue) async throws -> String {
        let expected = try requiredExpectedVersion(arguments)
        try requireBottomLayerVersion(expected)
        let rawTemplate = stringArgument("template", arguments) ?? "pop"
        guard let template = WordCaptionTemplate(rawValue: rawTemplate) else {
            throw BottomLayerFailure.message(
                "template 不支持：\(rawTemplate)。可选 \(WordCaptionTemplate.allCases.map(\.rawValue).joined(separator: " / "))。"
            )
        }
        let fontSize = try agentNumber("font_size", arguments) ?? 0.06
        guard (0.02...0.2).contains(fontSize) else {
            throw BottomLayerFailure.message("font_size 必须在 0.02 到 0.2 之间。")
        }
        let positionY = try agentNumber("position_y", arguments) ?? 0.36
        guard (-0.45...0.45).contains(positionY) else {
            throw BottomLayerFailure.message("position_y 必须在 -0.45 到 0.45 之间。")
        }
        let maxWords = intArgument("max_words_per_line", arguments) ?? 1
        guard (1...8).contains(maxWords) else {
            throw BottomLayerFailure.message("max_words_per_line 必须在 1 到 8 之间。")
        }
        let trackName = (stringArgument("track_name", arguments) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let projectSnapshot = project
        let assets = bottomLayerAssets()
        let seqID = sequenceID
        let transcript: TimelineTranscript
        do {
            transcript = try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                return try service.timelineTranscript(
                    project: projectSnapshot,
                    sequenceID: seqID
                )
            }.value
        } catch {
            throw BottomLayerFailure.message("读取逐词转写失败：\(error.localizedDescription)")
        }
        try requireBottomLayerVersion(expected)
        guard !transcript.words.isEmpty else {
            throw BottomLayerFailure.message(
                "时间线没有可用逐词转写。请先用 index_media_library 索引带口播的素材。"
            )
        }
        let pieces: [WordCaptionPiece]
        do {
            pieces = try WordCaptionPlanner.pieces(
                for: transcript,
                template: template,
                options: WordCaptionOptions(
                    maxWordsPerLine: maxWords,
                    minimumDurationSeconds: 0.05,
                    denominator: 1_000
                )
            )
        } catch {
            throw BottomLayerFailure.message("规划逐词字幕失败：\(error.localizedDescription)")
        }
        guard !pieces.isEmpty else {
            throw BottomLayerFailure.message("逐词字幕为空。")
        }
        let style = SubtitleStyle(
            fontSize: fontSize,
            positionY: positionY
        )
        let track: Track
        do {
            track = try WordCaptionClipBuilder.track(
                for: pieces,
                name: trackName.isEmpty ? "逐词字幕 · \(template.displayName)" : trackName,
                style: style
            )
        } catch {
            throw BottomLayerFailure.message("生成字幕片段失败：\(error.localizedDescription)")
        }
        var sequence = try agentSequence()
        sequence = try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: [track] + sequence.tracks,
            markers: sequence.markers
        )
        _ = commitBottomLayerEdit(project: try agentWithSequence(sequence))
        return try jsonString([
            "template": template.rawValue,
            "caption_count": pieces.count,
            "track_id": track.id.description,
            "word_count": transcript.words.count,
            "timeline_version": bridgeTimelineVersion
        ])
    }

    // MARK: Lottie overlay

// swiftlint:disable:next function_body_length
    func addLottieOverlayTool(_ arguments: JSONValue) async throws -> String {
        let expected = try requiredExpectedVersion(arguments)
        try requireBottomLayerVersion(expected)
        let input = try inputURL(required: "input_path", arguments: arguments)
        let output: URL
        if stringArgument("output_path", arguments) != nil {
            output = try outputURL(required: "output_path", arguments: arguments)
        } else {
            let name = "lottie-overlay-\(UUID().uuidString.prefix(8)).mov"
            output = bottomLayerRoot().appendingPathComponent(name)
        }
        let document: LottieDocument
        do {
            document = try LottieDocument(contentsOf: input)
            _ = try await LottieExporter().export(document, to: output)
        } catch {
            throw BottomLayerFailure.message("Lottie 渲染失败：\(error)")
        }
        let renderedDuration: RationalTime
        do {
            renderedDuration = try await Self.duration(of: output)
        } catch {
            throw BottomLayerFailure.message("无法读取渲染结果时长：\(output.lastPathComponent)")
        }
        var duration = renderedDuration
        if let requested = try agentNumber("duration_seconds", arguments) {
            guard requested > 0, requested <= EditTime.seconds(renderedDuration) + 0.001 else {
                throw BottomLayerFailure.message("duration_seconds 必须在 0 到渲染时长之间。")
            }
            duration = try agentTime(requested, name: "duration_seconds")
        }
        let startSeconds = try agentNumber("start_seconds", arguments) ?? 0
        guard startSeconds >= 0 else {
            throw BottomLayerFailure.message("start_seconds 不能为负。")
        }
        let start = try agentTime(startSeconds, name: "start_seconds")
        let destRange: TimeRange
        do {
            destRange = try TimeRange(start: start, end: start + duration)
        } catch {
            throw BottomLayerFailure.message("叠加片段的时间范围无效。")
        }
        try requireBottomLayerVersion(expected)
        let assetID = AssetID()
        let trackName = (stringArgument("track_name", arguments) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trackID = TrackID()
        let clip: Clip
        do {
            clip = try Clip(
                assetID: assetID,
                sourceKind: .video,
                sourceRange: try TimeRange(start: .zero, end: duration),
                destRange: destRange
            )
        } catch {
            throw BottomLayerFailure.message("生成 Lottie 叠加片段失败：\(error.localizedDescription)")
        }
        guard let track = try? Track(
            id: trackID,
            kind: .video,
            name: trackName.isEmpty ? "Lottie 叠加" : trackName,
            clips: [clip]
        ) else {
            throw BottomLayerFailure.message("无法创建 Lottie 叠加轨道。")
        }
        var sequence = try agentSequence()
        sequence = try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: [track] + sequence.tracks,
            markers: sequence.markers
        )
        var assets = assetURLs
        assets[assetID] = output
        var durations = assetDurations
        durations[assetID] = renderedDuration
        var kinds = assetKinds
        kinds[assetID] = .video
        _ = commitBottomLayerEdit(project: try agentWithSequence(sequence), assets: assets)
        assetDurations = durations
        assetKinds = kinds
        return try jsonString([
            "asset_id": assetID.description,
            "clip_id": clip.id.description,
            "track_id": trackID.description,
            "output_path": output.path,
            "duration_seconds": EditTime.seconds(duration),
            "timeline_version": bridgeTimelineVersion
        ])
    }
}
