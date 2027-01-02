import AutoEdit
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct BottomLayerAudioToolsTests {
    private func requestData(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [])
    }

    private func decode(_ data: Data) throws -> NLEToolBridgeResponse {
        try JSONDecoder().decode(NLEToolBridgeResponse.self, from: data)
    }

    private func call(
        _ tool: String,
        _ arguments: [String: Any],
        on model: TimelineDemoModel
    ) async throws -> NLEToolBridgeResponse {
        try decode(
            await model.handleToolBridge(
                try requestData(["op": "call", "tool": tool, "arguments": arguments])
            )
        )
    }

    private func trackSeconds(_ tracks: [Track]) -> Double {
        tracks.flatMap(\.clips).reduce(0) { $0 + EditTime.seconds($1.destRange.duration) }
    }

    @Test("new audio/transcript tools are present in the bridge descriptors")
    func descriptorsIncludeNewTools() {
        let names = Set(AppAgentToolBridge.descriptors().map(\.name))
        for tool in [
            "add_transcript_captions",
            "remove_transcript_words",
            "analyze_audio_sync",
            "diarize_timeline",
            "denoise_and_apply_clip"
        ] {
            #expect(names.contains(tool))
        }
        #expect(Set(AppAgentToolBridge.bottomLayerToolNames).count == 12)
    }

    @Test("add_transcript_captions rejects missing transcripts, missing version and stale versions")
    func addCaptionsErrorPaths() async throws {
        let model = TimelineDemoModel()
        let before = model.project
        let version = model.bridgeTimelineVersion

        let missing = try await call("add_transcript_captions", [:], on: model)
        #expect(missing.succeeded)
        #expect(missing.isError == true)
        #expect(missing.text?.contains("expected_timeline_version") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)
        #expect(!model.canUndo)

        let stale = try await call(
            "add_transcript_captions",
            ["expected_timeline_version": version - 1],
            on: model
        )
        #expect(stale.isError == true)
        #expect(stale.text?.contains("版本冲突") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)

        let empty = try await call(
            "add_transcript_captions",
            ["expected_timeline_version": version],
            on: model
        )
        #expect(empty.isError == true)
        #expect(empty.text?.contains("转写") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)
        #expect(!model.canUndo)
    }

    @Test("caption planner inserts a top text track, commits once and undoes cleanly")
    // swiftlint:disable:next function_body_length
    func captionPlannerCommitsAndUndoes() throws {
        let model = TimelineDemoModel()
        let before = model.project
        let sequence = try #require(model.currentSequence)
        let clip = try #require(sequence.tracks.flatMap(\.clips).first)
        let start = try #require(TranscriptTimeGrid.round(seconds: 0.5, denominator: 1_000, rounding: .nearest))
        let end = try #require(TranscriptTimeGrid.round(seconds: 1.5, denominator: 1_000, rounding: .nearest))
        let word = TimelineWord(
            id: "w1",
            assetID: clip.assetID.description,
            trackID: sequence.tracks[0].id,
            clipID: clip.id,
            segmentIndex: 0,
            wordIndex: 0,
            text: "你好，世界。",
            sourceStart: start,
            sourceEnd: end,
            destinationStart: start,
            destinationEnd: end,
            isClipped: false
        )
        let transcript = TimelineTranscript(
            sequenceID: sequence.id,
            words: [word],
            segments: [],
            missingAssetIDs: []
        )
        let captions = BottomLayerEditPlanner.captions(
            for: transcript,
            fontSize: 0.08,
            positionY: -0.7,
            maxCharacters: 20
        )
        #expect(!captions.isEmpty)
        let planned = try BottomLayerEditPlanner.addingCaptionTrack(
            captions: captions,
            name: "字幕",
            to: before,
            sequenceID: sequence.id
        )
        #expect(planned.count == captions.count)
        let updated = try #require(planned.project.sequences.first { $0.id == sequence.id })
        let top = try #require(updated.tracks.first)
        #expect(top.id == planned.trackID)
        #expect(top.name == "字幕")
        #expect(top.kind == .video)
        #expect(top.clips.count == captions.count)
        let first = try #require(top.clips.first)
        #expect(first.sourceKind == .text)
        #expect(first.text?.fontSize == 0.08)
        #expect(abs(first.transform.positionY + 0.7) < 0.0001)
        #expect(updated.tracks.count == sequence.tracks.count + 1)

        let version = model.commitBottomLayerEdit(project: planned.project)
        #expect(version == 2)
        #expect(model.bridgeTimelineVersion == 2)
        #expect(model.currentSequence?.tracks.first?.name == "字幕")
        #expect(model.canUndo)
        model.undo()
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == 2)
    }
}

extension BottomLayerAudioToolsTests {
    @Test("remove_transcript_words ripples all tracks, commits once and rejects stale or empty input")
    // swiftlint:disable:next function_body_length
    func removeRangesAndGuards() async throws {
        let model = TimelineDemoModel()
        let before = model.project
        let sequence = try #require(model.currentSequence)
        let beforeTracks = sequence.tracks
        let beforeVideoSeconds = trackSeconds(sequence.tracks.filter { $0.kind == .video })
        let beforeAllSeconds = trackSeconds(sequence.tracks)
        let version = model.bridgeTimelineVersion

        let stale = try await call(
            "remove_transcript_words",
            [
                "expected_timeline_version": version - 1,
                "ranges": [["start_seconds": 0.5, "end_seconds": 1.0]]
            ],
            on: model
        )
        #expect(stale.isError == true)
        #expect(stale.text?.contains("版本冲突") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)

        let noSelector = try await call(
            "remove_transcript_words",
            ["expected_timeline_version": version],
            on: model
        )
        #expect(noSelector.isError == true)
        #expect(noSelector.text?.contains("word_ids") == true)
        #expect(model.project == before)

        let unmatched = try await call(
            "remove_transcript_words",
            [
                "expected_timeline_version": version,
                "ranges": [["start_seconds": 100.0, "end_seconds": 101.0]]
            ],
            on: model
        )
        #expect(unmatched.isError == true)
        #expect(unmatched.text?.contains("没有命中") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)

        let invalidRange = try await call(
            "remove_transcript_words",
            [
                "expected_timeline_version": version,
                "ranges": [["start_seconds": 2.0, "end_seconds": 1.0]]
            ],
            on: model
        )
        #expect(invalidRange.isError == true)
        #expect(invalidRange.text?.contains("区间无效") == true)
        #expect(model.project == before)

        let response = try await call(
            "remove_transcript_words",
            [
                "expected_timeline_version": version,
                "ranges": [["start_seconds": 0.5, "end_seconds": 1.0]],
                "padding_seconds": 0
            ],
            on: model
        )
        #expect(response.succeeded)
        #expect(response.isError == false)
        #expect(model.bridgeTimelineVersion == version + 1)
        #expect(model.canUndo)
        let after = try #require(model.currentSequence)
        let afterVideoSeconds = trackSeconds(after.tracks.filter { $0.kind == .video })
        let afterAllSeconds = trackSeconds(after.tracks)
        #expect(abs((beforeVideoSeconds - afterVideoSeconds) - 0.5) < 0.002)
        #expect(abs((beforeAllSeconds - afterAllSeconds) - 0.5 * Double(beforeTracks.filter { !$0.clips.isEmpty }.count)) < 0.002)
        for track in after.tracks {
            let clips = track.clips.sorted { $0.destRange.start < $1.destRange.start }
            for (left, right) in zip(clips, clips.dropFirst()) {
                #expect(left.destRange.end <= right.destRange.start)
            }
            #expect(clips.allSatisfy { $0.destRange.start >= .zero })
        }
        #expect(response.text?.contains("timeline_version") == true)

        model.undo()
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version + 1)
    }

    @Test("word selection and range merging are pure and deterministic")
    func wordRemovalPlanning() throws {
        let model = TimelineDemoModel()
        let sequence = try #require(model.currentSequence)
        let clip = try #require(sequence.tracks.flatMap(\.clips).first)
        let start = try #require(TranscriptTimeGrid.round(seconds: 1.0, denominator: 1_000, rounding: .nearest))
        let end = try #require(TranscriptTimeGrid.round(seconds: 1.2, denominator: 1_000, rounding: .nearest))
        let word = TimelineWord(
            id: "w1",
            assetID: clip.assetID.description,
            trackID: sequence.tracks[0].id,
            clipID: clip.id,
            segmentIndex: 0,
            wordIndex: 0,
            text: "嗯",
            sourceStart: start,
            sourceEnd: end,
            destinationStart: start,
            destinationEnd: end,
            isClipped: false
        )
        let ranges = try BottomLayerEditPlanner.wordRemovalRanges(words: [word], paddingSeconds: 0.02)
        #expect(ranges.count == 1)
        let range = try #require(ranges.first)
        #expect(range.start < start)
        #expect(range.end > end)
        let merged = BottomLayerEditPlanner.mergedRanges([
            range,
            try BottomLayerEditPlanner.timeRange(startSeconds: 2.0, endSeconds: 2.5),
            try BottomLayerEditPlanner.timeRange(startSeconds: 2.4, endSeconds: 3.0)
        ])
        #expect(merged.count == 2)
        #expect(abs(EditTime.seconds(merged[1].duration) - 1.0) < 0.002)
        #expect(throws: BottomLayerFailure.self) {
            try BottomLayerEditPlanner.paddingTime(seconds: 0.9)
        }
    }

    @Test("sync, diarization and denoise tools fail readably without modifying the timeline")
    func readonlyAndDenoiseErrorPaths() async throws {
        let model = TimelineDemoModel()
        let before = model.project
        let version = model.bridgeTimelineVersion

        let noArgs = try await call("analyze_audio_sync", [:], on: model)
        #expect(noArgs.isError == true)
        #expect(noArgs.text?.contains("reference") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)

        let missingAsset = try await call(
            "analyze_audio_sync",
            ["reference_asset_id": "missing-reference", "target_asset_id": "missing-target"],
            on: model
        )
        #expect(missingAsset.isError == true)
        #expect(missingAsset.text?.contains("未找到已导入素材") == true)
        #expect(model.project == before)

        let diarize = try await call("diarize_timeline", [:], on: model)
        #expect(diarize.isError == true)
        #expect(diarize.text?.contains("说话人分离") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)

        let diarizeInvalid = try await call("diarize_timeline", ["max_speakers": 99], on: model)
        #expect(diarizeInvalid.isError == true)
        #expect(diarizeInvalid.text?.contains("max_speakers") == true)

        let denoiseNoVersion = try await call("denoise_and_apply_clip", [:], on: model)
        #expect(denoiseNoVersion.isError == true)
        #expect(denoiseNoVersion.text?.contains("expected_timeline_version") == true)
        #expect(model.project == before)

        let denoiseStale = try await call(
            "denoise_and_apply_clip",
            ["expected_timeline_version": version - 1],
            on: model
        )
        #expect(denoiseStale.isError == true)
        #expect(denoiseStale.text?.contains("版本冲突") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)

        let denoiseNoSelection = try await call(
            "denoise_and_apply_clip",
            ["expected_timeline_version": version],
            on: model
        )
        #expect(denoiseNoSelection.isError == true)
        #expect(denoiseNoSelection.text?.contains("没有关联的已导入素材") == true)
        #expect(model.project == before)
        #expect(model.bridgeTimelineVersion == version)
        #expect(!model.canUndo)
    }
}
