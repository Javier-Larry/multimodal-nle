import AutoEdit
import Foundation

@MainActor
extension BottomLayerController {
    // MARK: Timeline handwriting

    func addCaptionsToTimeline(_ model: TimelineDemoModel) {
        let version = model.bridgeTimelineVersion
        run("正在用时间线转写生成字幕并写入新文字轨…") {
            let result = try await model.addTranscriptCaptions(
                expectedVersion: version,
                request: AddTranscriptCaptionsRequest()
            )
            return "已生成字幕：\(result.inserted) 条，轨道「\(result.trackName)」，"
                + "时间线版本 v\(result.timelineVersion)。可撤销，并已自动保存。"
        }
    }

    func removeTranscriptWordsFromTimeline(_ model: TimelineDemoModel) {
        let text = removalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            message = "先输入要删除的转写文字（精确匹配时间线转写里的一个词或短语）。"
            return
        }
        let version = model.bridgeTimelineVersion
        run(
            "正在从时间线 ripple 删除转写文字「\(text)」…",
            onSuccess: { [weak self] in
                guard let self else { return }
                self.removalText = ""
                self.loadTranscript(model)
            },
            work: {
                let result = try await model.removeTranscriptWords(
                    expectedVersion: version,
                    request: RemoveTranscriptWordsRequest(texts: [text])
                )
                let seconds = String(format: "%.2f", result.deletedDurationSeconds)
                return "已删除 \(result.removedWordCount) 个词，ripple 闭合 \(result.ranges.count) 段"
                    + "（共 \(seconds) 秒），时间线版本 v\(result.timelineVersion)。可撤销，并已自动保存。"
            }
        )
    }

    func denoiseAndInsertTrack(_ model: TimelineDemoModel) {
        let version = model.bridgeTimelineVersion
        run("正在降噪选中片段并插入新「降噪音频」轨…") {
            let result = try await model.denoiseAndApplyClip(
                expectedVersion: version,
                clipID: nil,
                outputPath: nil,
                strength: 0.8
            )
            let reduction = result.measuredNoiseReductionDB.map { String(format: "%.1f dB", $0) } ?? "—"
            let start = String(format: "%.2f", result.startSeconds)
            let duration = String(format: "%.2f", result.insertedDurationSeconds)
            return "已降噪并插入轨道「\(result.trackName)」：从 \(start) 秒起 \(duration) 秒，"
                + "实测降噪 \(reduction)，时间线版本 v\(result.timelineVersion)。"
                + "原片段保留，如需只听降噪版本请手动静音或删除原片段。"
        }
    }

    func analyzeAudioSync(_ model: TimelineDemoModel) {
        let assets = model.bottomLayerAssets().filter { $0.kind != .image }
        let ids = assets.map(\.id.description)
        let reference = syncReferenceAsset.isEmpty ? ids.first : syncReferenceAsset
        let fallbackTarget = ids.count > 1 ? ids[1] : nil
        let target = syncTargetAsset.isEmpty ? fallbackTarget : syncTargetAsset
        guard let reference, let target, reference != target else {
            message = "音画同步分析需要两个不同的已导入音视频素材，请先导入素材。"
            return
        }
        run("正在用互相关分析两段音频的同步偏移…") {
            let analysis = try await model.analyzeAudioAlignment(
                referenceAssetID: reference,
                referenceClipID: nil,
                targetAssetID: target,
                targetClipID: nil,
                searchRangeSeconds: nil,
                minimumConfidence: nil
            )
            let result = analysis.result
            let offset = String(format: "%+.3f", result.offsetSeconds)
            let confidence = String(format: "%.3f", result.confidence)
            let shift = String(format: "%+.3f", -result.offsetSeconds)
            return "同步分析完成：offset \(offset) 秒（target 相对 reference 的延迟），置信度 \(confidence)。"
                + "把 target 移动 \(shift) 秒即可对齐；本操作只读，未修改时间线。"
        }
    }

    func diarizeTimeline(_ model: TimelineDemoModel) {
        run("正在对时间线素材做本机说话人分离…") {
            let summaries = try await model.diarizeTimelineAssets(maxSpeakers: 4, numSpeakers: nil)
            let lines = summaries.map { summary -> String in
                guard let diarization = summary.diarization else {
                    return "\(summary.name)：分析失败 — \(summary.failure ?? "未知错误")"
                }
                let speakers = diarization.speakers > 0 ? "\(diarization.speakers) 位" : "未检出"
                let turns = diarization.segments.prefix(6).map { turn in
                    String(format: "%.2f–%.2fs 说话人 %d", turn.start, turn.end, turn.speaker)
                }.joined(separator: "；")
                let suffix = diarization.segments.count > 6 ? "…" : ""
                return "\(summary.name)：说话人 \(speakers)，\(diarization.segments.count) 段（\(turns)\(suffix)）"
            }
            return lines.joined(separator: "\n") + "\n本操作只读，未修改时间线。"
        }
    }
}
