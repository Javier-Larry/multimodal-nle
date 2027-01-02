import AutoEdit
import EditTools
import Foundation
import TimelineCore

// MARK: - Tool text

extension TimelineDemoModel {
    func analyzeSyncToolText(_ arguments: JSONValue) async throws -> String {
        let searchRange = doubleArgument("search_range_seconds", arguments)
        let minimumConfidence = doubleArgument("minimum_confidence", arguments).map { Float($0) }
        let analysis = try await analyzeAudioAlignment(
            referenceAssetID: stringArgument("reference_asset_id", arguments),
            referenceClipID: stringArgument("reference_clip_id", arguments),
            targetAssetID: stringArgument("target_asset_id", arguments),
            targetClipID: stringArgument("target_clip_id", arguments),
            searchRangeSeconds: searchRange,
            minimumConfidence: minimumConfidence
        )
        let result = analysis.result
        let offset = result.offsetSeconds
        let advice: String
        if abs(offset) < 0.0005 {
            advice = "两段音频已对齐（偏移约 0 秒）。"
        } else if offset > 0 {
            advice = String(
                format: "target 比 reference 晚 %.3f 秒；把 target 向左移动（或裁掉片头）%.3f 秒可对齐。",
                offset,
                offset
            )
        } else {
            advice = String(
                format: "target 比 reference 早 %.3f 秒；把 target 向右移动 %.3f 秒可对齐。",
                -offset,
                -offset
            )
        }
        let payload: [String: Any] = [
            "ok": true,
            "reference_asset_id": analysis.referenceAssetID,
            "target_asset_id": analysis.targetAssetID,
            "offset_seconds": result.offsetSeconds,
            "confidence": Double(result.confidence),
            "lag_samples": result.lagSamples,
            "sample_rate": result.sampleRate,
            "compared_samples": result.comparedSamples,
            "reference_duration_seconds": result.referenceDurationSeconds,
            "target_duration_seconds": result.targetDurationSeconds,
            "suggested_target_shift_seconds": -result.offsetSeconds,
            "advice": advice
        ]
        return try jsonString(payload)
    }

    func diarizeToolText(_ arguments: JSONValue) async throws -> String {
        let maxSpeakers = intArgument("max_speakers", arguments) ?? 4
        let numSpeakers = intArgument("num_speakers", arguments)
        let summaries = try await diarizeTimelineAssets(
            maxSpeakers: maxSpeakers,
            numSpeakers: numSpeakers
        )
        let rows: [[String: Any]] = summaries.map { summary in
            var row: [String: Any] = [
                "asset_id": summary.assetID,
                "name": summary.name
            ]
            if let diarization = summary.diarization {
                row["speakers"] = diarization.speakers
                row["turns"] = diarization.segments.map { segment in
                    [
                        "start_seconds": segment.start,
                        "end_seconds": segment.end,
                        "speaker": segment.speaker
                    ]
                }
            }
            if let failure = summary.failure {
                row["error"] = failure
            }
            return row
        }
        let totalTurns = summaries.compactMap(\.diarization).reduce(0) { $0 + $1.segments.count }
        let payload: [String: Any] = [
            "ok": true,
            "assets": rows,
            "speaker_turn_count": totalTurns,
            "failed_asset_count": summaries.filter { $0.failure != nil }.count
        ]
        return try jsonString(payload)
    }

    func denoiseApplyToolText(_ arguments: JSONValue) async throws -> String {
        let version = try requiredExpectedVersion(arguments)
        let clipID: ClipID?
        if let raw = stringArgument("clip_id", arguments), !raw.isEmpty {
            guard let parsed = parseClipID(raw) else {
                throw BottomLayerFailure.message("clip_id 不是有效的 UUID：\(raw)。")
            }
            clipID = parsed
        } else {
            clipID = nil
        }
        let strength = doubleArgument("strength", arguments) ?? 0.8
        let result = try await denoiseAndApplyClip(
            expectedVersion: version,
            clipID: clipID,
            outputPath: stringArgument("output_path", arguments),
            strength: strength
        )
        let payload: [String: Any] = [
            "ok": true,
            "output_path": result.outputPath,
            "asset_id": result.assetID.description,
            "clip_id": result.clipID.description,
            "track_id": result.trackID.description,
            "track_name": result.trackName,
            "start_seconds": result.startSeconds,
            "duration_seconds": result.insertedDurationSeconds,
            "channel_count": result.channelCount,
            "measured_noise_reduction_db": result.measuredNoiseReductionDB.map { $0 as Any } ?? NSNull(),
            "timeline_version": result.timelineVersion,
            "note": "原片段已保留；降噪音频已插入新轨道「\(result.trackName)」。如需只听降噪版本，请手动静音或删除原片段。"
        ]
        return try jsonString(payload)
    }
}
