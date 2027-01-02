import AutoEdit
import Foundation
import TimelineCore

// MARK: - Detached caption and transcript workers

extension TimelineDemoModel {
    func plannedCaptions(
        request: AddTranscriptCaptionsRequest,
        project: Project,
        sequenceID: SequenceID,
        assets: [MediaAsset]
    ) async throws -> [TranscriptCaption] {
        do {
            return try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                let transcript = try service.timelineTranscript(
                    project: project,
                    sequenceID: sequenceID
                )
                guard !transcript.words.isEmpty else {
                    if transcript.missingAssetIDs.isEmpty {
                        throw BottomLayerFailure.message(
                            "当前时间线没有可用的转写文字（可能只有音乐、图片或静音素材）；"
                                + "请先执行「索引全部素材」生成转写。"
                        )
                    }
                    let missing = transcript.missingAssetIDs.prefix(8).joined(separator: "、")
                    throw BottomLayerFailure.message(
                        "当前时间线缺少可用的转写文字（未索引素材：\(missing)）；"
                            + "请先执行「索引全部素材」生成转写。"
                    )
                }
                let planned = BottomLayerEditPlanner.captions(
                    for: transcript,
                    fontSize: request.fontSize,
                    positionY: request.positionY,
                    maxCharacters: request.maxCharsPerLine
                )
                guard !planned.isEmpty else {
                    throw BottomLayerFailure.message(
                        "时间线转写无法生成有效字幕（没有可用的字幕行），未做任何修改。"
                    )
                }
                return planned
            }.value
        } catch let failure as BottomLayerFailure {
            throw failure
        } catch let failure as MediaLibraryError {
            throw BottomLayerFailure.message("获取时间线转写失败：\(failure.localizedDescription)")
        } catch {
            throw BottomLayerFailure.message("生成字幕失败：\(error.localizedDescription)")
        }
    }

    func removalPlan(
        request: RemoveTranscriptWordsRequest,
        project: Project,
        sequenceID: SequenceID,
        assets: [MediaAsset]
    ) async throws -> (words: [TimelineWord], ranges: [TimeRange]) {
        let usesWordIDs = !request.wordIDs.isEmpty
        let wantedIDs = Set(request.wordIDs)
        let wantedTexts = Set(request.texts)
        let paddingSeconds = request.paddingSeconds
        do {
            return try await Task.detached(priority: .userInitiated) {
                let service = MediaLibraryService(assets: assets)
                defer { service.shutdown() }
                let transcript = try service.timelineTranscript(
                    project: project,
                    sequenceID: sequenceID
                )
                let matched = transcript.words.filter { word in
                    usesWordIDs ? wantedIDs.contains(word.id) : wantedTexts.contains(word.text)
                }
                guard !matched.isEmpty else {
                    throw BottomLayerFailure.message(
                        "未找到匹配的转写词：请先调用 get_timeline_transcript 确认词 id 或文字，未做任何修改。"
                    )
                }
                let removal = try BottomLayerEditPlanner.wordRemovalRanges(
                    words: matched,
                    paddingSeconds: paddingSeconds
                )
                guard !removal.isEmpty else {
                    throw BottomLayerFailure.message("匹配的词没有可删除的时间区间，未做任何修改。")
                }
                return (matched, removal)
            }.value
        } catch let failure as BottomLayerFailure {
            throw failure
        } catch let failure as MediaLibraryError {
            throw BottomLayerFailure.message("获取时间线转写失败：\(failure.localizedDescription)")
        } catch {
            throw BottomLayerFailure.message("计算删除区间失败：\(error.localizedDescription)")
        }
    }
}
