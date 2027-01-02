import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

// MARK: - Audio sync, diarization and denoise-to-track

extension TimelineDemoModel {
    func parseClipID(_ raw: String) -> ClipID? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: trimmed) else { return nil }
        return ClipID(rawValue: uuid)
    }

    private func resolveImportedAudioURL(
        assetID: String?,
        clipID: String?,
        role: String
    ) throws -> (assetID: AssetID, url: URL) {
        if let rawAsset = assetID?.trimmingCharacters(in: .whitespacesAndNewlines), !rawAsset.isEmpty {
            let normalized = rawAsset.lowercased()
            guard let match = assetURLs.first(where: {
                $0.key.description.lowercased() == normalized
            }) else {
                throw BottomLayerFailure.message(
                    "未找到已导入素材 \(role)_asset_id=\(rawAsset)；请先导入素材。"
                )
            }
            return (match.key, match.value)
        }
        if let rawClip = clipID?.trimmingCharacters(in: .whitespacesAndNewlines), !rawClip.isEmpty {
            guard let parsed = parseClipID(rawClip) else {
                throw BottomLayerFailure.message("\(role)_clip_id 不是有效的 UUID：\(rawClip)。")
            }
            guard let sequence = currentSequence else {
                throw BottomLayerFailure.message("当前没有可用的序列。")
            }
            guard let clip = sequence.tracks.flatMap(\.clips).first(where: { $0.id == parsed }) else {
                throw BottomLayerFailure.message("未在当前序列找到片段 \(role)_clip_id=\(rawClip)。")
            }
            guard let url = assetURLs[clip.assetID] else {
                throw BottomLayerFailure.message(
                    "片段 \(role)_clip_id=\(rawClip) 没有关联的已导入素材。"
                )
            }
            return (clip.assetID, url)
        }
        throw BottomLayerFailure.message("需要 \(role)_asset_id 或 \(role)_clip_id。")
    }

    /// Cross-correlates two imported audio/video assets without touching the
    /// timeline. Positive `offsetSeconds` means target content starts later.
    func analyzeAudioAlignment( // swiftlint:disable:this function_parameter_count
        referenceAssetID: String?,
        referenceClipID: String?,
        targetAssetID: String?,
        targetClipID: String?,
        searchRangeSeconds: Double?,
        minimumConfidence: Float?
    ) async throws -> AudioSyncAnalysis {
        let reference = try resolveImportedAudioURL(
            assetID: referenceAssetID,
            clipID: referenceClipID,
            role: "reference"
        )
        let target = try resolveImportedAudioURL(
            assetID: targetAssetID,
            clipID: targetClipID,
            role: "target"
        )
        if let searchRangeSeconds {
            guard searchRangeSeconds.isFinite, searchRangeSeconds >= 0 else {
                throw BottomLayerFailure.message(
                    "search_range_seconds 必须是非负有限数，收到 \(searchRangeSeconds)。"
                )
            }
        }
        let confidence = minimumConfidence ?? AudioSyncAnalyzer.defaultMinimumConfidence
        guard confidence.isFinite, (0...1).contains(confidence) else {
            throw BottomLayerFailure.message("minimum_confidence 必须在 0 到 1 之间。")
        }
        do {
            let result = try await AudioSyncAnalyzer.align(
                reference: reference.url,
                target: target.url,
                searchRange: searchRangeSeconds,
                minimumConfidence: confidence
            )
            return AudioSyncAnalysis(
                referenceAssetID: reference.assetID.description,
                targetAssetID: target.assetID.description,
                result: result
            )
        } catch {
            throw BottomLayerFailure.message("音频同步分析失败：\(Self.audioSyncMessage(error))")
        }
    }

    private static func audioSyncMessage(_ error: AudioSyncError) -> String {
        if let inputMessage = audioInputMessage(error) { return inputMessage }
        switch error {
        case let .invalidSampleRate(rate):
            return "采样率无效：\(rate)"
        case let .invalidSearchRange(range):
            return "搜索范围无效：\(range)"
        case let .invalidMinimumConfidence(value):
            return "最低置信度无效：\(value)"
        case let .inputTooLong(maximumCombinedSamples):
            return "输入过长（最大 \(maximumCombinedSamples) 采样点）"
        case .insufficientOverlap:
            return "两段音频没有足够的重叠可比较"
        case .analysisFailed:
            return "互相关分析计算失败"
        case let .lowConfidence(best, required):
            return String(
                format: "置信度不足（最佳 %.3f，需要 %.3f）；可尝试缩短参考片段或确认两段素材包含相同声音",
                best,
                required
            )
        default:
            return "音频同步分析失败"
        }
    }

    private static func audioInputMessage(_ error: AudioSyncError) -> String? {
        switch error {
        case let .unreadable(url):
            return "无法读取或解码音频：\(url.lastPathComponent)"
        case let .noAudioTrack(url):
            return "文件没有音频轨：\(url.lastPathComponent)"
        case .unsupportedFormat:
            return "音频格式不支持解码为浮点 PCM"
        case .emptyReference:
            return "参考音频为空"
        case .emptyTarget:
            return "目标音频为空"
        case .silentReference:
            return "参考音频接近静音，无法计算互相关"
        case .silentTarget:
            return "目标音频接近静音，无法计算互相关"
        default:
            return nil
        }
    }

    /// Speaker-diarizes each audio/video asset referenced by the current
    /// sequence. Read-only; per-asset failures are reported, and the call only
    /// fails when no asset could be analyzed.
    func diarizeTimelineAssets(
        maxSpeakers: Int,
        numSpeakers: Int?
    ) async throws -> [AssetDiarizationSummary] {
        try validateSpeakerOptions(maxSpeakers: maxSpeakers, numSpeakers: numSpeakers)
        guard let sequence = currentSequence else {
            throw BottomLayerFailure.message("当前没有可分析的序列。")
        }
        var seen = Set<AssetID>()
        let orderedIDs = sequence.tracks.flatMap(\.clips).map(\.assetID).filter {
            seen.insert($0).inserted
        }
        let wanted = Set(orderedIDs)
        let assets = bottomLayerAssets().filter { wanted.contains($0.id) }
        let analyzable = assets.filter { !MediaAsset.isImageURL($0.url) }
        guard !analyzable.isEmpty else {
            if assets.isEmpty {
                throw BottomLayerFailure.message("当前时间线没有可做说话人分离的已导入素材。")
            }
            throw BottomLayerFailure.message("当前时间线只有图片素材，没有可做说话人分离的音频或视频。")
        }
        return try await Task.detached(priority: .userInitiated) {
            let service = MediaLibraryService(assets: analyzable)
            defer { service.shutdown() }
            var summaries: [AssetDiarizationSummary] = []
            for asset in analyzable {
                do {
                    let diarization = try service.diarize(
                        asset: asset,
                        maxSpeakers: maxSpeakers,
                        numSpeakers: numSpeakers
                    )
                    summaries.append(
                        AssetDiarizationSummary(
                            assetID: asset.id.description,
                            name: asset.displayName,
                            diarization: diarization,
                            failure: nil
                        )
                    )
                } catch {
                    summaries.append(
                        AssetDiarizationSummary(
                            assetID: asset.id.description,
                            name: asset.displayName,
                            diarization: nil,
                            failure: error.localizedDescription
                        )
                    )
                }
            }
            return summaries
        }.value
    }

    private func validateSpeakerOptions(maxSpeakers: Int, numSpeakers: Int?) throws {
        guard (1...8).contains(maxSpeakers) else {
            throw BottomLayerFailure.message("max_speakers 必须在 1 到 8 之间，收到 \(maxSpeakers)。")
        }
        if let numSpeakers {
            guard (1...8).contains(numSpeakers), numSpeakers <= maxSpeakers else {
                throw BottomLayerFailure.message(
                    "num_speakers 必须在 1 到 max_speakers（\(maxSpeakers)）之间，收到 \(numSpeakers)。"
                )
            }
        }
    }

    /// Denoises the source audio of one clip into a project-directory WAV and
    /// inserts the result on a new "降噪音频" track aligned to the original
    /// clip's destination start. The original clip is left untouched.
    func denoiseAndApplyClip( // swiftlint:disable:this function_body_length cyclomatic_complexity
        expectedVersion: Int,
        clipID: ClipID?,
        outputPath: String?,
        strength: Double
    ) async throws -> DenoiseApplyResult {
        try requireBottomLayerVersion(expectedVersion)
        guard strength.isFinite, (0...1).contains(strength) else {
            throw BottomLayerFailure.message("strength 必须在 0 到 1 之间，收到 \(strength)。")
        }
        let targetClipID: ClipID
        if let clipID {
            targetClipID = clipID
        } else if let selected = selectedClip?.id {
            targetClipID = selected
        } else {
            throw BottomLayerFailure.message("请先选中一个片段，或提供 clip_id。")
        }
        guard let sequence = currentSequence else {
            throw BottomLayerFailure.message("当前没有可用的序列。")
        }
        guard let clip = sequence.tracks.flatMap(\.clips).first(where: { $0.id == targetClipID }) else {
            throw BottomLayerFailure.message("未在当前序列找到片段 clip_id=\(targetClipID.description)。")
        }
        guard clip.sourceKind == .video else {
            throw BottomLayerFailure.message(
                "片段 \(targetClipID.description) 是文字/图片/嵌套片段，没有可降噪的源音频。"
            )
        }
        guard let input = assetURLs[clip.assetID] else {
            throw BottomLayerFailure.message("片段没有关联的已导入素材，无法降噪。")
        }
        let defaultName = "降噪音频-\(clip.id.description.prefix(8)).wav"
        let output = try outputURL(
            required: "output_path",
            arguments: .object(["output_path": .string(outputPath ?? defaultName)])
        )
        let resolvedInput = input.standardizedFileURL.resolvingSymlinksInPath()
        let resolvedOutput = output.standardizedFileURL.resolvingSymlinksInPath()
        guard resolvedInput.path != resolvedOutput.path else {
            throw BottomLayerFailure.message("输出路径不能覆盖原始素材文件，请换一个文件名。")
        }
        let report: AudioDenoiseReport
        do {
            try FileManager.default.createDirectory(
                at: output.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            report = try await Task.detached(priority: .userInitiated) {
                try await AudioDenoiser.denoise(
                    input: input,
                    output: output,
                    options: AudioDenoiseOptions(strength: Float(strength))
                )
            }.value
        } catch {
            throw BottomLayerFailure.message("降噪失败：\(error.localizedDescription)")
        }
        if expectedVersion != bridgeTimelineVersion {
            try? FileManager.default.removeItem(at: output)
            try requireBottomLayerVersion(expectedVersion)
        }
        guard let outputDuration = TranscriptTimeGrid.round(
            seconds: report.durationSeconds,
            denominator: 1_000,
            rounding: .floor
        ), outputDuration > .zero else {
            try? FileManager.default.removeItem(at: output)
            throw BottomLayerFailure.message("降噪结果没有有效的音频时长，未修改时间线。")
        }
        let newAssetID = AssetID()
        let newClipID = ClipID()
        let updated: Project
        let trackID: TrackID
        let sourceRange: TimeRange
        let destDuration: RationalTime
        do {
            let existingTrackIDs = Set(sequence.tracks.map(\.id))
            let withTrack = try project.addingTrack(
                kind: .audio,
                name: BottomLayerEditPlanner.denoiseTrackName,
                in: sequence.id
            )
            guard let added = withTrack.sequences
                .first(where: { $0.id == sequence.id })?
                .tracks.first(where: { !existingTrackIDs.contains($0.id) }) else {
                throw BottomLayerFailure.message("无法创建降噪音频轨道。")
            }
            trackID = added.id
            let desiredStart: RationalTime
            if clip.speed.isNormal, clip.sourceRange.start < outputDuration {
                desiredStart = clip.sourceRange.start
            } else {
                desiredStart = .zero
            }
            let available = try outputDuration - desiredStart
            let sourceLimit = min(clip.sourceRange.duration, available)
            destDuration = min(clip.destRange.duration, sourceLimit)
            guard destDuration > .zero else {
                throw BottomLayerFailure.message("降噪后的音频时长不足，无法与原片段对齐。")
            }
            let end = try desiredStart + destDuration
            guard let range = try? TimeRange(start: desiredStart, end: end) else {
                throw BottomLayerFailure.message("降噪后的音频时长不足，无法与原片段对齐。")
            }
            sourceRange = range
            updated = try withTrack.insertingClip(
                assetID: newAssetID,
                sourceRange: sourceRange,
                at: clip.destRange.start,
                in: sequence.id,
                track: trackID,
                id: newClipID,
                audioMode: .embedded
            )
        } catch let failure as BottomLayerFailure {
            try? FileManager.default.removeItem(at: output)
            throw failure
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw BottomLayerFailure.message("插入降噪音频失败，时间线未修改：\(error.localizedDescription)")
        }
        assetDurations[newAssetID] = outputDuration
        var updatedAssets = assetURLs
        updatedAssets[newAssetID] = output
        let version = commitBottomLayerEdit(project: updated, assets: updatedAssets)
        return DenoiseApplyResult(
            outputPath: output.path,
            assetID: newAssetID,
            clipID: newClipID,
            trackID: trackID,
            trackName: BottomLayerEditPlanner.denoiseTrackName,
            startSeconds: EditTime.seconds(clip.destRange.start),
            insertedDurationSeconds: EditTime.seconds(destDuration),
            channelCount: report.channelCount,
            measuredNoiseReductionDB: report.measuredNoiseReductionDB,
            timelineVersion: version
        )
    }
}
