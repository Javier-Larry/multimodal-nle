import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

// MARK: - Requests and results

struct AddTranscriptCaptionsRequest: Sendable {
    var fontSize: Double = 0.055
    var positionY: Double = -0.8
    var maxCharsPerLine: Int?
    var trackName: String = "字幕"
}

struct CaptionSummary: Sendable, Hashable {
    let text: String
    let startSeconds: Double
    let endSeconds: Double
}

struct TranscriptCaptionsResult: Sendable {
    let inserted: Int
    let trackID: TrackID
    let trackName: String
    let timelineVersion: Int
    let captions: [CaptionSummary]
}

struct TranscriptRemovalRange: Sendable, Hashable {
    let startSeconds: Double
    let endSeconds: Double
}

struct RemoveTranscriptWordsRequest: Sendable {
    var wordIDs: [String] = []
    var texts: [String] = []
    var ranges: [TranscriptRemovalRange] = []
    var paddingSeconds: Double = 0.02
}

struct TranscriptWordsResult: Sendable {
    let removedWordCount: Int
    let ranges: [TranscriptRemovalRange]
    let deletedDurationSeconds: Double
    let timelineVersion: Int
}

struct AudioSyncAnalysis: Sendable {
    let referenceAssetID: String
    let targetAssetID: String
    let result: AudioSyncResult
}

struct AssetDiarizationSummary: Sendable {
    let assetID: String
    let name: String
    let diarization: SpeakerDiarization?
    let failure: String?
}

struct DenoiseApplyResult: Sendable {
    let outputPath: String
    let assetID: AssetID
    let clipID: ClipID
    let trackID: TrackID
    let trackName: String
    let startSeconds: Double
    let insertedDurationSeconds: Double
    let channelCount: Int
    let measuredNoiseReductionDB: Double?
    let timelineVersion: Int
}

// MARK: - Pure timeline planning

/// Pure transforms shared by the native capability center and the MCP tools.
/// Every transform returns a new immutable project and leaves versioning,
/// undo and persistence to the caller.
enum BottomLayerEditPlanner {
    static let captionDefaultFontSize = 0.055
    static let captionDefaultPositionY = -0.8
    static let denoiseTrackName = "降噪音频"

    /// Sorted, non-overlapping merge of explicit destination ranges.
    static func mergedRanges(_ ranges: [TimeRange]) -> [TimeRange] {
        let sorted = ranges.filter { !$0.isEmpty }.sorted { $0.start < $1.start }
        var result: [TimeRange] = []
        for range in sorted {
            if let last = result.last, range.start <= last.end {
                if range.end > last.end, let merged = try? TimeRange(start: last.start, end: range.end) {
                    result[result.count - 1] = merged
                }
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// Caption look in normalized ClipText coordinates. Negative `positionY`
    /// sits lower on screen, matching the project's subtitle tool defaults.
    static func captionLook(fontSize: Double, positionY: Double) -> SubtitleStyle {
        let base = TranscriptCaptionStyle.default.subtitle
        return SubtitleStyle(
            fontName: base.fontName,
            fontSize: fontSize,
            color: base.color,
            alignment: base.alignment,
            strokeWidth: base.strokeWidth,
            strokeColor: base.strokeColor,
            backgroundColor: base.backgroundColor,
            backgroundOpacity: base.backgroundOpacity,
            positionY: positionY
        )
    }

    /// Plans captions from an existing timeline transcript. The planner's
    /// anchor resolution is bypassed on purpose so the signed tool position
    /// reaches `ClipText` and the clip transform unchanged.
    static func captions(
        for transcript: TimelineTranscript,
        fontSize: Double,
        positionY: Double,
        maxCharacters: Int?
    ) -> [TranscriptCaption] {
        let look = captionLook(fontSize: fontSize, positionY: positionY)
        var options = TranscriptCaptionOptions.default
        if let maxCharacters {
            options.maxCharacters = maxCharacters
        }
        let anchored = TranscriptCaptionStyle(anchor: .center, subtitle: look)
        return TranscriptCaptionPlanner.captions(for: transcript, options: options, style: anchored).map { caption in
            TranscriptCaption(
                id: caption.id,
                text: caption.text,
                destinationRange: caption.destinationRange,
                words: caption.words,
                positionY: positionY,
                style: look
            )
        }
    }

    static func captionTrack(captions: [TranscriptCaption], name: String) throws -> Track {
        try TranscriptCaptionPlanner.textTrack(for: captions, name: name)
    }

    /// Inserts an explicit non-empty track into a sequence. Video tracks go to
    /// the top so captions/overlays stay above the picture; audio tracks go
    /// last. The whole project is rebuilt so L1 validation runs again.
    static func addingTrack(
        _ track: Track,
        to project: Project,
        sequenceID: SequenceID,
        atTop: Bool
    ) throws -> Project {
        guard let seqIndex = project.sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw BottomLayerFailure.message("找不到当前序列。")
        }
        let sequence = project.sequences[seqIndex]
        var tracks = sequence.tracks
        if atTop {
            tracks.insert(track, at: 0)
        } else {
            tracks.append(track)
        }
        let updatedSequence = try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: tracks,
            markers: sequence.markers
        )
        var sequences = project.sequences
        sequences[seqIndex] = updatedSequence
        return try Project(
            schemaVersion: project.schemaVersion,
            frameRate: project.frameRate,
            sequences: sequences
        )
    }

    struct CaptionTrackPlan {
        let project: Project
        let trackID: TrackID
        let count: Int
    }

    static func addingCaptionTrack(
        captions: [TranscriptCaption],
        name: String,
        to project: Project,
        sequenceID: SequenceID
    ) throws -> CaptionTrackPlan {
        let track = try captionTrack(captions: captions, name: name)
        let updated = try addingTrack(track, to: project, sequenceID: sequenceID, atTop: true)
        return CaptionTrackPlan(project: updated, trackID: track.id, count: track.clips.count)
    }

    /// Converts seconds to a half-open rational range on the shared 1 ms grid.
    static func timeRange(
        startSeconds: Double,
        endSeconds: Double,
        denominator: Int64 = 1_000
    ) throws -> TimeRange {
        guard startSeconds.isFinite, endSeconds.isFinite, startSeconds >= 0, endSeconds > startSeconds,
              let start = TranscriptTimeGrid.round(
                  seconds: startSeconds,
                  denominator: denominator,
                  rounding: .floor
              ),
              let end = TranscriptTimeGrid.round(
                  seconds: endSeconds,
                  denominator: denominator,
                  rounding: .ceil
              ),
              end > start
        else {
            throw BottomLayerFailure.message(
                "时间区间无效：start_seconds=\(startSeconds)，end_seconds=\(endSeconds)。"
            )
        }
        return try TimeRange(start: start, end: end)
    }

    static func paddingTime(seconds: Double) throws -> RationalTime {
        guard seconds.isFinite, (0...0.5).contains(seconds) else {
            throw BottomLayerFailure.message("padding_seconds 必须在 0 到 0.5 之间，收到 \(seconds)。")
        }
        return TranscriptTimeGrid.round(seconds: seconds, denominator: 1_000, rounding: .nearest) ?? .zero
    }

    static func wordRemovalRanges(words: [TimelineWord], paddingSeconds: Double) throws -> [TimeRange] {
        let padding = try paddingTime(seconds: paddingSeconds)
        let options = WordRemovalOptions(padding: padding)
        return WordRemovalPlanner.wordRemovalRanges(selectedWords: words, options: options)
    }

    /// Ripple-deletes merged ranges from every track so picture and sound
    /// stay aligned. An empty result is rejected so callers never bump the
    /// timeline version for a no-op edit.
    static func removingRanges(
        _ ranges: [TimeRange],
        from project: Project,
        sequenceID: SequenceID
    ) throws -> Project {
        let merged = mergedRanges(ranges)
        guard !merged.isEmpty else {
            throw BottomLayerFailure.message("没有可删除的有效区间，未做任何修改。")
        }
        let updated = try project.rippleDeletingRanges(merged, in: sequenceID)
        guard updated != project else {
            throw BottomLayerFailure.message("所选词/区间没有命中任何时间线片段，未做修改。")
        }
        return updated
    }
}
