import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

// MARK: - Caption and transcript-word edits

extension TimelineDemoModel {
    func requireBottomLayerVersion(_ expected: Int) throws {
        guard expected == bridgeTimelineVersion else {
            throw BottomLayerFailure.message(
                "版本冲突（version_conflict）：expected_timeline_version=\(expected)，"
                    + "当前时间线版本为 \(bridgeTimelineVersion)。未做任何修改。"
            )
        }
    }

    private func validatedCaptionRequest(
        _ request: AddTranscriptCaptionsRequest
    ) throws -> AddTranscriptCaptionsRequest {
        var result = request
        guard result.fontSize.isFinite,
              SubtitleStyle.fontSizeRange.contains(result.fontSize) else {
            throw BottomLayerFailure.message(
                "font_size 必须在 0.02 到 0.4 之间，收到 \(request.fontSize)。"
            )
        }
        guard result.positionY.isFinite, (-0.9...0.9).contains(result.positionY) else {
            throw BottomLayerFailure.message(
                "position_y 必须在 -0.9 到 0.9 之间（负值靠下），收到 \(request.positionY)。"
            )
        }
        if let maxChars = result.maxCharsPerLine, !(1...200).contains(maxChars) {
            throw BottomLayerFailure.message(
                "max_chars_per_line 必须在 1 到 200 之间，收到 \(maxChars)。"
            )
        }
        result.trackName = result.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.trackName.isEmpty {
            result.trackName = "字幕"
        }
        guard result.trackName.count <= 60 else {
            throw BottomLayerFailure.message("track_name 不能超过 60 个字符。")
        }
        return result
    }

    /// Generates captions from the current timeline transcript and inserts
    /// them on a new top text track. Transcription/sidecar work runs detached;
    /// the timeline mutation, undo snapshot and persistence happen on the
    /// main actor after re-checking the expected version.
    func addTranscriptCaptions(
        expectedVersion: Int,
        request rawRequest: AddTranscriptCaptionsRequest
    ) async throws -> TranscriptCaptionsResult {
        let request = try validatedCaptionRequest(rawRequest)
        try requireBottomLayerVersion(expectedVersion)
        let project = self.project
        let sequenceID = self.sequenceID
        let assets = bottomLayerAssets()
        let captions = try await plannedCaptions(
            request: request,
            project: project,
            sequenceID: sequenceID,
            assets: assets
        )
        try requireBottomLayerVersion(expectedVersion)
        let updated: Project
        let trackID: TrackID
        do {
            let outcome = try BottomLayerEditPlanner.addingCaptionTrack(
                captions: captions,
                name: request.trackName,
                to: project,
                sequenceID: sequenceID
            )
            updated = outcome.project
            trackID = outcome.trackID
        } catch let failure as BottomLayerFailure {
            throw failure
        } catch {
            throw BottomLayerFailure.message("创建字幕轨道失败：\(error.localizedDescription)")
        }
        let version = commitBottomLayerEdit(project: updated)
        return TranscriptCaptionsResult(
            inserted: captions.count,
            trackID: trackID,
            trackName: request.trackName,
            timelineVersion: version,
            captions: captions.map { caption in
                CaptionSummary(
                    text: caption.text,
                    startSeconds: EditTime.seconds(caption.destinationRange.start),
                    endSeconds: EditTime.seconds(caption.destinationRange.end)
                )
            }
        )
    }

    /// Removes words (by id or exact text) or explicit destination ranges from
    /// the current sequence with a whole-timeline ripple delete so every track
    /// closes the same gap and stays in sync.
    func removeTranscriptWords(
        expectedVersion: Int,
        request: RemoveTranscriptWordsRequest
    ) async throws -> TranscriptWordsResult {
        try requireBottomLayerVersion(expectedVersion)
        _ = try BottomLayerEditPlanner.paddingTime(seconds: request.paddingSeconds)
        let usesWordIDs = !request.wordIDs.isEmpty
        let usesTexts = !usesWordIDs && !request.texts.isEmpty
        let usesRanges = !usesWordIDs && !usesTexts && !request.ranges.isEmpty
        guard usesWordIDs || usesTexts || usesRanges else {
            throw BottomLayerFailure.message(
                "remove_transcript_words 需要 word_ids、texts 或 ranges 之一，未做任何修改。"
            )
        }
        let project = self.project
        let sequenceID = self.sequenceID
        let assets = bottomLayerAssets()
        let plan: (words: [TimelineWord], ranges: [TimeRange])
        if usesWordIDs || usesTexts {
            plan = try await removalPlan(
                request: request,
                project: project,
                sequenceID: sequenceID,
                assets: assets
            )
        } else {
            plan = ([], try request.ranges.map { item in
                try BottomLayerEditPlanner.timeRange(
                    startSeconds: item.startSeconds,
                    endSeconds: item.endSeconds
                )
            })
        }
        let matchedWords = plan.words
        let ranges = plan.ranges
        try requireBottomLayerVersion(expectedVersion)
        let updated: Project
        do {
            updated = try BottomLayerEditPlanner.removingRanges(
                ranges,
                from: project,
                sequenceID: sequenceID
            )
        } catch let failure as BottomLayerFailure {
            throw failure
        } catch {
            throw BottomLayerFailure.message("删除转写区间失败，时间线未修改：\(error.localizedDescription)")
        }
        let version = commitBottomLayerEdit(project: updated)
        return transcriptWordsResult(
            matchedWordCount: matchedWords.count,
            ranges: ranges,
            version: version
        )
    }

    private func transcriptWordsResult(
        matchedWordCount: Int,
        ranges: [TimeRange],
        version: Int
    ) -> TranscriptWordsResult {
        let merged = BottomLayerEditPlanner.mergedRanges(ranges)
        return TranscriptWordsResult(
            removedWordCount: matchedWordCount,
            ranges: merged.map { range in
                TranscriptRemovalRange(
                    startSeconds: EditTime.seconds(range.start),
                    endSeconds: EditTime.seconds(range.end)
                )
            },
            deletedDurationSeconds: merged.reduce(0) { $0 + EditTime.seconds($1.duration) },
            timelineVersion: version
        )
    }
}

// MARK: - MCP dispatch

extension TimelineDemoModel {
    static let bottomLayerEditToolNames: Set<String> = [
        "add_transcript_captions",
        "remove_transcript_words",
        "analyze_audio_sync",
        "diarize_timeline",
        "denoise_and_apply_clip"
    ]

    /// Returns nil for tools owned by `BottomLayerTools.swift`, so the original
    /// read/export handlers keep their existing implementation.
    func callBottomLayerEditTool(_ tool: String, arguments: JSONValue) async -> Data? {
        guard Self.bottomLayerEditToolNames.contains(tool) else { return nil }
        do {
            let text = try await bottomLayerEditToolText(tool, arguments: arguments)
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: text, isError: false)
            )
        } catch let failure as BottomLayerFailure {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: true, text: failure.text, isError: true)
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

    private func bottomLayerEditToolText(_ tool: String, arguments: JSONValue) async throws -> String {
        switch tool {
        case "add_transcript_captions":
            return try await addCaptionsToolText(arguments)
        case "remove_transcript_words":
            return try await removeWordsToolText(arguments)
        case "analyze_audio_sync":
            return try await analyzeSyncToolText(arguments)
        case "diarize_timeline":
            return try await diarizeToolText(arguments)
        case "denoise_and_apply_clip":
            return try await denoiseApplyToolText(arguments)
        default:
            throw BottomLayerFailure.message("未知能力工具：\(tool)")
        }
    }

    private func addCaptionsToolText(_ arguments: JSONValue) async throws -> String {
        let version = try requiredExpectedVersion(arguments)
        let fontSize = doubleArgument("font_size", arguments)
            ?? BottomLayerEditPlanner.captionDefaultFontSize
        let positionY = doubleArgument("position_y", arguments)
            ?? BottomLayerEditPlanner.captionDefaultPositionY
        let maxChars = intArgument("max_chars_per_line", arguments)
        let trackName = stringArgument("track_name", arguments) ?? "字幕"
        let result = try await addTranscriptCaptions(
            expectedVersion: version,
            request: AddTranscriptCaptionsRequest(
                fontSize: fontSize,
                positionY: positionY,
                maxCharsPerLine: maxChars,
                trackName: trackName
            )
        )
        let payload: [String: Any] = [
            "ok": true,
            "inserted": result.inserted,
            "track_id": result.trackID.description,
            "track_name": result.trackName,
            "timeline_version": result.timelineVersion,
            "captions": result.captions.map { caption in
                [
                    "text": caption.text,
                    "start_seconds": caption.startSeconds,
                    "end_seconds": caption.endSeconds
                ]
            }
        ]
        return try jsonString(payload)
    }

    private func removeWordsToolText(_ arguments: JSONValue) async throws -> String {
        let version = try requiredExpectedVersion(arguments)
        let wordIDs = try stringArrayArgument("word_ids", arguments) ?? []
        let texts = try stringArrayArgument("texts", arguments) ?? []
        let ranges = try removalRangesArgument(arguments)
        let padding = doubleArgument("padding_seconds", arguments) ?? 0.02
        let result = try await removeTranscriptWords(
            expectedVersion: version,
            request: RemoveTranscriptWordsRequest(
                wordIDs: wordIDs,
                texts: texts,
                ranges: ranges,
                paddingSeconds: padding
            )
        )
        let payload: [String: Any] = [
            "ok": true,
            "removed_word_count": result.removedWordCount,
            "removed_ranges": result.ranges.map { range in
                ["start_seconds": range.startSeconds, "end_seconds": range.endSeconds]
            },
            "deleted_duration_seconds": result.deletedDurationSeconds,
            "timeline_version": result.timelineVersion
        ]
        return try jsonString(payload)
    }

    func requiredExpectedVersion(_ arguments: JSONValue) throws -> Int {
        guard case let .object(fields) = arguments,
              case let .integer(raw)? = fields["expected_timeline_version"],
              let value = Int(exactly: raw) else {
            throw BottomLayerFailure.message("缺少必填整数参数 expected_timeline_version。未做任何修改。")
        }
        return value
    }

    private func stringArrayArgument(_ name: String, _ arguments: JSONValue) throws -> [String]? {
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

    func numberValue(_ value: JSONValue?) -> Double? {
        switch value {
        case let .number(number)?: return number
        case let .integer(number)?: return Double(number)
        default: return nil
        }
    }

    private func removalRangesArgument(_ arguments: JSONValue) throws -> [TranscriptRemovalRange] {
        guard case let .object(fields) = arguments, let raw = fields["ranges"] else { return [] }
        guard case let .array(items) = raw else {
            throw BottomLayerFailure.message("ranges 必须是 {start_seconds, end_seconds} 对象数组。")
        }
        return try items.map { item in
            guard case let .object(object) = item,
                  let start = numberValue(object["start_seconds"]),
                  let end = numberValue(object["end_seconds"]) else {
                throw BottomLayerFailure.message(
                    "ranges 每项需要数字 start_seconds 与 end_seconds。"
                )
            }
            guard start.isFinite, end.isFinite, start >= 0, end > start else {
                throw BottomLayerFailure.message(
                    "ranges 区间无效：start_seconds 必须 >= 0 且小于 end_seconds。"
                )
            }
            return TranscriptRemovalRange(startSeconds: start, endSeconds: end)
        }
    }
}
