// swiftlint:disable cyclomatic_complexity file_length function_body_length identifier_name redundant_sendable type_body_length
import AVFoundation
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

public struct MediaToolCall: Codable, Sendable {
    public let tool: String
    public let arguments: JSONValue
    public let expectedTimelineVersion: Int

    public init(
        tool: String,
        arguments: JSONValue = .object([:]),
        expectedTimelineVersion: Int = 0
    ) {
        self.tool = tool
        self.arguments = arguments
        self.expectedTimelineVersion = expectedTimelineVersion
    }

    private enum CodingKeys: String, CodingKey {
        case tool
        case arguments
        case expectedTimelineVersion = "expected_timeline_version"
    }
}

private struct RemoveSilenceArgs: Codable {
    let clipID: ClipID
    let thresholdDb: Double?
    let margin: Double?
    let minimumSilence: Double?
    let minimumKept: Double?

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case thresholdDb = "threshold_db"
        case margin
        case minimumSilence = "minimum_silence"
        case minimumKept = "minimum_kept"
    }
}

private struct NormalizeLoudnessArgs: Codable {
    let clipID: ClipID
    let targetLufs: Double?

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case targetLufs = "target_lufs"
    }
}

private struct MeasureLoudnessArgs: Codable {
    let clipID: ClipID?
    let sequenceID: SequenceID?

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case sequenceID = "sequence_id"
    }
}

private struct AnalyzeMusicStructureArgs: Codable {
    let assetID: AssetID?
    let clipID: ClipID?
    let sequenceID: SequenceID?

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case clipID = "clip_id"
        case sequenceID = "sequence_id"
    }
}

private struct MeasureAudioLevelsArgs: Codable {
    let clipID: ClipID

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
    }
}

private struct TargetSpec: Codable {
    let kind: String
    let x: Double?
    let y: Double?
    let width: Double?
    let height: Double?

    func model() throws -> TrackingTarget {
        switch kind {
        case "face":
            return .face
        case "rect":
            guard let x, let y, let width, let height,
                  x.isFinite, y.isFinite, width.isFinite, height.isFinite
            else {
                throw ToolError(.invalidArgument, "rect target needs x, y, width, height")
            }
            return .rect(CGRect(x: x, y: y, width: width, height: height))
        case "point":
            guard let x, let y, x.isFinite, y.isFinite else {
                throw ToolError(.invalidArgument, "point target needs x and y")
            }
            return .point(CGPoint(x: x, y: y))
        default:
            throw ToolError(.invalidArgument, "unknown target kind: \(kind)")
        }
    }
}

private struct TrackTextArgs: Codable {
    let textClipID: ClipID
    let target: TargetSpec?
    let followScale: Double?
    let smoothingRadius: Int?
    let simplifyTolerance: Double?

    private enum CodingKeys: String, CodingKey {
        case textClipID = "text_clip_id"
        case target
        case followScale = "follow_scale"
        case smoothingRadius = "smoothing_radius"
        case simplifyTolerance = "simplify_tolerance"
    }
}

private struct TrackMaskArgs: Codable {
    let clipID: ClipID
    let maskID: MaskID
    let target: TargetSpec?
    let smoothingRadius: Int?
    let simplifyTolerance: Double?

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case maskID = "mask_id"
        case target
        case smoothingRadius = "smoothing_radius"
        case simplifyTolerance = "simplify_tolerance"
    }
}

private struct TrackTargetsArgs: Codable {
    let clipID: ClipID
    let targets: [TargetSpec]
    let includeSamples: Bool?

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case targets
        case includeSamples = "include_samples"
    }
}

struct GenerateClipArgs: Codable {
    let kind: String
    let title: String
    let subtitle: String?
    let durationSeconds: Double
    let width: Int?
    let height: Int?
    let primary: ClipColorRGBA?
    let accent: ClipColorRGBA?
    let outputPath: String?
    let seed: UInt64?

    private enum CodingKeys: String, CodingKey {
        case kind
        case title
        case subtitle
        case durationSeconds = "duration_seconds"
        case width
        case height
        case primary
        case accent
        case outputPath = "output_path"
        case seed
    }
}

struct CreativePlanArgs: Codable {
    let topic: String
    let durationSeconds: Double
    let tone: String?
    let style: String?
    let pacing: String?
    let seed: UInt64?
    let maxConcepts: Int?
    let musicAssetID: AssetID?

    private enum CodingKeys: String, CodingKey {
        case topic
        case durationSeconds = "duration_seconds"
        case tone
        case style
        case pacing
        case seed
        case maxConcepts = "max_concepts"
        case musicAssetID = "music_asset_id"
    }
}

struct CreativeApplyArgs: Codable {
    let topic: String
    let durationSeconds: Double
    let tone: String?
    let style: String?
    let pacing: String?
    let seed: UInt64?
    let maxConcepts: Int?
    let musicAssetID: AssetID?
    let concept: String?
    let outputDirectory: String?

    private enum CodingKeys: String, CodingKey {
        case topic
        case durationSeconds = "duration_seconds"
        case tone
        case style
        case pacing
        case seed
        case maxConcepts = "max_concepts"
        case musicAssetID = "music_asset_id"
        case concept
        case outputDirectory = "output_directory"
    }
}

/// Media-aware tool layer. It shares the optimistic-version and structured
/// error contract with `EditTools`, but performs AVFoundation/Vision analysis
/// in `RenderPipeline` and `AutoEdit` because the pure L1 engine never touches
/// media files.
@MainActor
public struct MediaToolEngine: Sendable {
    public var project: Project
    public var timelineVersion: Int
    public var assets: [AssetID: URL]
    var pendingAssets: [AssetID: URL] = [:]

    public static let readOnlyTools: Set<String> = [
        "analyze_music_structure",
        "measure_loudness",
        "measure_audio_levels",
        "track_targets",
        "plan_creative_edit",
        "generate_supplemental_clip",
        "generate_3d_text"
    ]

    public init(
        project: Project,
        timelineVersion: Int = 0,
        assets: [AssetID: URL] = [:]
    ) {
        self.project = project
        self.timelineVersion = timelineVersion
        self.assets = assets
    }

    public mutating func apply(_ call: MediaToolCall) async -> ToolResult {
        let isReadOnly = Self.readOnlyTools.contains(call.tool)
        if !isReadOnly, call.expectedTimelineVersion != timelineVersion {
            return ToolResult(
                isOK: false,
                timelineVersion: timelineVersion,
                error: ToolError(
                    .versionConflict,
                    "Expected timeline version \(call.expectedTimelineVersion) but current version is \(timelineVersion)."
                )
            )
        }
        do {
            pendingAssets = [:]
            let (updated, payload) = try await perform(call)
            if !isReadOnly {
                project = updated
                timelineVersion += 1
            }
            assets.merge(pendingAssets) { _, new in new }
            return ToolResult(
                isOK: true,
                timelineVersion: timelineVersion,
                result: payload
            )
        } catch let error as ToolError {
            return ToolResult(
                isOK: false,
                timelineVersion: timelineVersion,
                error: error
            )
        } catch {
            return ToolResult(
                isOK: false,
                timelineVersion: timelineVersion,
                error: mapError(error)
            )
        }
    }

    private mutating func perform(
        _ call: MediaToolCall
    ) async throws -> (Project, JSONValue) {
        switch call.tool {
        case "remove_silence":
            return try await removeSilence(args(call))
        case "normalize_clip_loudness":
            return try await normalizeLoudness(args(call))
        case "analyze_music_structure":
            return try await analyzeMusicStructure(args(call))
        case "measure_loudness":
            return try await measureLoudness(args(call))
        case "measure_audio_levels":
            return try await measureAudioLevels(args(call))
        case "track_text":
            return try await trackText(args(call))
        case "track_mask":
            return try await trackMask(args(call))
        case "track_targets":
            return try await trackTargets(args(call))
        case "generate_supplemental_clip":
            return try await generateSupplementalClip(args(call))
        case "plan_creative_edit":
            return try await planCreativeEdit(args(call))
        case "apply_creative_edit":
            return try await applyCreativeEdit(args(call))
        case "generate_3d_text":
            return try await generate3DText(args(call))
        case "apply_3d_text":
            return try await apply3DText(args(call))
        default:
            throw ToolError(.invalidArgument, "Unknown media tool: \(call.tool)")
        }
    }

    private func args<Value: Decodable>(_ call: MediaToolCall) throws -> Value {
        do {
            let data = try JSONEncoder().encode(call.arguments)
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw ToolError(
                .invalidArgument,
                "Invalid arguments for \(call.tool): \(error)"
            )
        }
    }

    // MARK: - Silence

    private func removeSilence(
        _ args: RemoveSilenceArgs
    ) async throws -> (Project, JSONValue) {
        let clip = try requireClip(args.clipID)
        guard clip.sourceKind == .video,
              let url = assets[clip.assetID]
        else {
            throw ToolError(
                .notFound,
                "Clip \(args.clipID) has no local media URL for audio analysis."
            )
        }
        guard let sequenceID = sequenceID(containing: clip.id) else {
            throw ToolError(.notFound, "Sequence for clip \(args.clipID) not found.")
        }
        let options = SilenceDetectionOptions(
            thresholdDb: args.thresholdDb,
            margin: args.margin ?? 0.12,
            minimumSilence: args.minimumSilence ?? 0.3,
            minimumKept: args.minimumKept ?? 0.15
        )
        let analysis: SilenceDetectionResult
        do {
            analysis = try await SilenceDetector.analyze(url: url, options: options)
        } catch {
            throw ToolError(.invalidArgument, "Audio analysis failed: \(error)")
        }
        let removed = try removedRanges(
            for: clip,
            kept: analysis.kept
        )
        guard !removed.isEmpty else {
            throw ToolError(
                .invariantViolation,
                "No silence was detected inside clip \(args.clipID)."
            )
        }
        let updated: Project
        do {
            updated = try project.rippleDeletingRanges(removed, in: sequenceID)
        } catch {
            throw mapError(error)
        }
        let removedSeconds = removed.reduce(0.0) {
            $0 + Double($1.duration.num) / Double($1.duration.den)
        }
        return (
            updated,
            .object([
                "removed_ranges": try JSONValue.encoding(removed),
                "removed_seconds": .number(removedSeconds),
                "threshold_db": .number(analysis.thresholdDb)
            ])
        )
    }

    private func removedRanges(
        for clip: Clip,
        kept: [SilenceSpan]
    ) throws -> [TimeRange] {
        let sourceStart = seconds(clip.sourceRange.start)
        let sourceEnd = seconds(clip.sourceRange.end)
        let speed = Double(clip.speed.num) / Double(clip.speed.den)
        let durationSeconds = seconds(clip.destRange.duration)
        let denominator: Int64 = 600
        var keptRanges: [TimeRange] = []
        for span in kept {
            let start = max(span.start, sourceStart)
            let end = min(span.end, sourceEnd)
            guard end > start else { continue }
            let localStart = (start - sourceStart) / speed
            let localEnd = (end - sourceStart) / speed
            guard let startTime = offset(localStart, denominator: denominator, max: durationSeconds),
                  let endTime = offset(localEnd, denominator: denominator, max: durationSeconds),
                  startTime < endTime,
                  let rangeStart = try? clip.destRange.start + startTime,
                  let rangeEnd = try? clip.destRange.start + endTime,
                  let range = try? TimeRange(start: rangeStart, end: rangeEnd)
            else {
                continue
            }
            keptRanges.append(range)
        }
        keptRanges.sort { $0.start < $1.start }
        var merged: [TimeRange] = []
        for range in keptRanges {
            if let last = merged.last, range.start <= last.end {
                let end = max(last.end, range.end)
                if let combined = try? TimeRange(start: last.start, end: end) {
                    merged[merged.count - 1] = combined
                }
            } else {
                merged.append(range)
            }
        }
        var removed: [TimeRange] = []
        var cursor = clip.destRange.start
        for range in merged {
            if range.start > cursor,
               let gap = try? TimeRange(start: cursor, end: range.start) {
                removed.append(gap)
            }
            cursor = max(cursor, range.end)
        }
        if cursor < clip.destRange.end,
           let gap = try? TimeRange(start: cursor, end: clip.destRange.end) {
            removed.append(gap)
        }
        return removed.filter { !$0.isEmpty }
    }

    private func offset(
        _ value: Double,
        denominator: Int64,
        max maximum: Double
    ) -> RationalTime? {
        let clamped = min(max(value, 0), maximum)
        return try? RationalTime(
            num: Int64((clamped * Double(denominator)).rounded()),
            den: denominator
        )
    }

    // MARK: - Loudness

    private func normalizeLoudness(
        _ args: NormalizeLoudnessArgs
    ) async throws -> (Project, JSONValue) {
        let clip = try requireClip(args.clipID)
        guard let url = assets[clip.assetID] else {
            throw ToolError(
                .notFound,
                "Clip \(args.clipID) has no local media URL."
            )
        }
        let target = args.targetLufs ?? -14
        let report: LoudnessReport
        do {
            report = try await LoudnessAnalyzer.analyze(url: url)
        } catch {
            throw ToolError(.invalidArgument, "Loudness analysis failed: \(error)")
        }
        guard let gain = report.attenuationGain(toTarget: target) else {
            if report.integratedLoudness > target {
                throw ToolError(
                    .invariantViolation,
                    "Boosting +\(target - report.integratedLoudness) dB needs a real DSP gain stage; attenuation only."
                )
            }
            throw ToolError(
                .invariantViolation,
                "Clip loudness is undefined or already at/below target."
            )
        }
        let audio: ClipAudioSettings
        do {
            audio = try ClipAudioSettings(
                gain: clip.audio.gain * gain,
                fadeIn: clip.audio.fadeIn,
                fadeOut: clip.audio.fadeOut,
                volumeKeyframes: clip.audio.volumeKeyframes
            )
        } catch {
            throw mapError(error)
        }
        let updated: Project
        do {
            updated = try project.settingClipAudio(args.clipID, audio: audio)
        } catch {
            throw mapError(error)
        }
        return (
            updated,
            .object([
                "applied_gain": .number(gain),
                "target_lufs": .number(target),
                "report": reportPayload(report)
            ])
        )
    }

    // MARK: - Music structure

    private func analyzeMusicStructure(
        _ args: AnalyzeMusicStructureArgs
    ) async throws -> (Project, JSONValue) {
        let resolved = try musicAnalysisAsset(args)
        let structure: MusicStructure
        do {
            structure = try await MusicStructureAnalyzer().analyze(url: resolved.url)
        } catch {
            throw ToolError(.invalidArgument, "Music structure analysis failed: \(error)")
        }
        return (
            project,
            .object([
                "asset_id": .string(resolved.assetID.description),
                "bpm": .number(structure.bpm),
                "beats_per_bar": .integer(Int64(structure.beatsPerBar)),
                "duration_seconds": .number(EditTime.seconds(structure.duration)),
                "confidence": .number(structure.confidence),
                "section_count": .integer(Int64(structure.sections.count)),
                "structure": try JSONValue.encoding(structure)
            ])
        )
    }

    private func musicAnalysisAsset(
        _ args: AnalyzeMusicStructureArgs
    ) throws -> (assetID: AssetID, url: URL) {
        if let assetID = args.assetID {
            guard let url = assets[assetID] else {
                throw ToolError(.notFound, "Asset \(assetID) has no local media URL.")
            }
            return (assetID, url)
        }
        if let clipID = args.clipID {
            let clip = try requireClip(clipID)
            guard let url = assets[clip.assetID] else {
                throw ToolError(.notFound, "Clip \(clipID) has no local media URL.")
            }
            return (clip.assetID, url)
        }
        let sequence: Sequence
        if let sequenceID = args.sequenceID {
            guard let found = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw ToolError(.notFound, "Sequence \(sequenceID) not found.")
            }
            sequence = found
        } else if let first = project.sequences.first {
            sequence = first
        } else {
            throw ToolError(.notFound, "Project has no sequence.")
        }
        let audioClips = sequence.tracks
            .filter { $0.kind == .audio }
            .flatMap(\.clips)
        guard let clip = audioClips.first(where: { assets[$0.assetID] != nil }) else {
            throw ToolError(
                .invariantViolation,
                "Sequence \(sequence.id) has no audio clip with a local media URL."
            )
        }
        guard let url = assets[clip.assetID] else {
            throw ToolError(.notFound, "Clip \(clip.id) has no local media URL.")
        }
        return (clip.assetID, url)
    }

    private func measureLoudness(
        _ args: MeasureLoudnessArgs
    ) async throws -> (Project, JSONValue) {
        if let clipID = args.clipID {
            let clip = try requireClip(clipID)
            guard let url = assets[clip.assetID] else {
                throw ToolError(.notFound, "Clip \(clipID) has no local media URL.")
            }
            let report: LoudnessReport
            do {
                report = try await LoudnessAnalyzer.analyze(url: url)
            } catch {
                throw ToolError(.invalidArgument, "Loudness analysis failed: \(error)")
            }
            return (project, reportPayload(report))
        }
        let sequence: Sequence
        if let sequenceID = args.sequenceID {
            guard let found = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw ToolError(.notFound, "Sequence \(sequenceID) not found.")
            }
            sequence = found
        } else if let first = project.sequences.first {
            sequence = first
        } else {
            throw ToolError(.notFound, "Project has no sequence.")
        }
        let plan: CompositionPlan
        do {
            plan = try CompositionPlan.make(sequence: sequence, in: project)
        } catch {
            throw ToolError(.invalidArgument, "Composition plan failed: \(error)")
        }
        let report: LoudnessReport?
        do {
            report = try await LoudnessAnalyzer.analyze(plan: plan, assets: assets)
        } catch {
            throw ToolError(.invalidArgument, "Sequence loudness failed: \(error)")
        }
        guard let report else {
            throw ToolError(.invariantViolation, "Sequence has no audio.")
        }
        return (project, reportPayload(report))
    }

    private func measureAudioLevels(
        _ args: MeasureAudioLevelsArgs
    ) async throws -> (Project, JSONValue) {
        let clip = try requireClip(args.clipID)
        guard let url = assets[clip.assetID] else {
            throw ToolError(.notFound, "Clip \(args.clipID) has no local media URL.")
        }
        let report: LoudnessReport
        do {
            report = try await LoudnessAnalyzer.analyze(url: url)
        } catch {
            throw ToolError(.invalidArgument, "Audio level analysis failed: \(error)")
        }
        return (
            project,
            .object([
                "sample_peak_db": decibels(report.samplePeak),
                "true_peak_db": decibels(report.truePeak),
                "momentary_max_lufs": decibels(report.momentaryMax),
                "short_term_max_lufs": decibels(report.shortTermMax)
            ])
        )
    }

    private func reportPayload(_ report: LoudnessReport) -> JSONValue {
        var fields: [String: JSONValue] = [
            "sample_rate": .number(report.sampleRate),
            "channel_count": .integer(Int64(report.channelCount)),
            "duration_seconds": .number(report.durationSeconds),
            "integrated_lufs": decibels(report.integratedLoudness),
            "momentary_max_lufs": decibels(report.momentaryMax),
            "short_term_max_lufs": decibels(report.shortTermMax),
            "true_peak_dbtp": decibels(report.truePeak),
            "sample_peak_dbfs": decibels(report.samplePeak)
        ]
        if let range = report.loudnessRange {
            fields["loudness_range_lu"] = .number(range)
        }
        return .object(fields)
    }

    private func decibels(_ value: Double) -> JSONValue {
        value.isFinite ? .number(value) : .null
    }

    // MARK: - Tracking

    private func trackText(
        _ args: TrackTextArgs
    ) async throws -> (Project, JSONValue) {
        let text = try requireClip(args.textClipID)
        guard text.sourceKind == .text else {
            throw ToolError(.invalidArgument, "Clip \(args.textClipID) is not a text clip.")
        }
        guard let sequenceID = sequenceID(containing: text.id),
              let sequence = project.sequences.first(where: { $0.id == sequenceID })
        else {
            throw ToolError(.notFound, "Sequence for text clip not found.")
        }
        guard let target = TextTrackingTargetResolver.resolve(
            textClipID: text.id,
            tracks: sequence.tracks,
            availableAssetIDs: Set(assets.keys)
        ),
        let video = project.sequences
            .flatMap({ $0.tracks.flatMap(\.clips) })
            .first(where: { $0.id == target.videoClipID }),
        let url = assets[video.assetID]
        else {
            throw ToolError(
                .notFound,
                "No overlapping video clip with a local URL under this text clip."
            )
        }
        let trackingTarget = try (args.target ?? TargetSpec(kind: "face", x: nil, y: nil, width: nil, height: nil)).model()
        let path = try await trackPath(
            url: url,
            sourceRange: target.sourceRange,
            target: trackingTarget
        )
        let result: TextTrackingResult
        do {
            result = try TextTracker.animation(
                samples: path.samples,
                timing: target.timing,
                baseTransform: text.transform,
                existing: text.animation,
                options: TextTrackingOptions(
                    smoothingRadius: args.smoothingRadius ?? 2,
                    simplifyTolerance: args.simplifyTolerance ?? 0.0008,
                    followScale: args.followScale ?? 0
                )
            )
            let updated = try project.settingClipAnimation(
                args.textClipID,
                animation: result.animation
            )
            return (
                updated,
                .object([
                    "target_video_clip_id": .string(target.videoClipID.description),
                    "keyframe_count": .integer(Int64(result.keyframeCount)),
                    "tracked_samples": .integer(Int64(result.trackedSamples)),
                    "lost_samples": .integer(Int64(result.lostSamples))
                ])
            )
        } catch let error as TimelineEditError {
            throw mapError(error)
        } catch {
            throw ToolError(.invariantViolation, "Tracking keyframes failed: \(error)")
        }
    }

    private func trackMask(
        _ args: TrackMaskArgs
    ) async throws -> (Project, JSONValue) {
        let clip = try requireClip(args.clipID)
        guard let url = assets[clip.assetID] else {
            throw ToolError(.notFound, "Clip \(args.clipID) has no local media URL.")
        }
        guard let mask = clip.masks.first(where: { $0.id == args.maskID }) else {
            throw ToolError(.notFound, "Mask \(args.maskID) not found on clip.")
        }
        let target = try (args.target ?? TargetSpec(kind: "face", x: nil, y: nil, width: nil, height: nil)).model()
        let path = try await trackPath(
            url: url,
            sourceRange: clip.sourceRange,
            target: target
        )
        let timing = TextTrackingTiming(
            sourceStart: clip.sourceRange.start,
            destinationOffset: .zero,
            clipDuration: clip.destRange.duration,
            speed: Double(clip.speed.num) / Double(clip.speed.den)
        )
        do {
            let result = try MaskTracker.keyframes(
                mask: mask,
                samples: path.samples,
                timing: timing,
                options: TextTrackingOptions(
                    smoothingRadius: args.smoothingRadius ?? 2,
                    simplifyTolerance: args.simplifyTolerance ?? 0.001,
                    followScale: 0
                )
            )
            let updated = try project.settingClipMaskKeyframes(
                args.clipID,
                maskID: args.maskID,
                keyframes: result.keyframes
            )
            return (
                updated,
                .object([
                    "keyframe_count": .integer(Int64(result.keyframes.count)),
                    "tracked_samples": .integer(Int64(result.trackedSamples)),
                    "lost_samples": .integer(Int64(result.lostSamples))
                ])
            )
        } catch let error as TimelineEditError {
            throw mapError(error)
        } catch {
            throw ToolError(.invariantViolation, "Mask tracking failed: \(error)")
        }
    }

    private func trackTargets(
        _ args: TrackTargetsArgs
    ) async throws -> (Project, JSONValue) {
        let clip = try requireClip(args.clipID)
        guard let url = assets[clip.assetID] else {
            throw ToolError(.notFound, "Clip \(args.clipID) has no local media URL.")
        }
        guard !args.targets.isEmpty else {
            throw ToolError(.invalidArgument, "targets must not be empty")
        }
        let targets = try args.targets.map { try $0.model() }
        let paths: [TrackingPath]
        do {
            paths = try await MotionTracker.track(
                assetURL: url,
                sourceRange: clip.sourceRange,
                targets: targets
            )
        } catch {
            throw ToolError(.invariantViolation, "Tracking failed: \(error)")
        }
        let includeSamples = args.includeSamples ?? false
        let payload: [JSONValue] = paths.map { path in
            let valid = path.validSamples
            var fields: [String: JSONValue] = [
                "sample_count": .integer(Int64(path.samples.count)),
                "lost_count": .integer(Int64(path.lostSampleCount))
            ]
            if let first = valid.first, let last = valid.last {
                fields["first_center_x"] = .number(first.centerX)
                fields["first_center_y"] = .number(first.centerY)
                fields["last_center_x"] = .number(last.centerX)
                fields["last_center_y"] = .number(last.centerY)
            }
            if includeSamples, let encoded = try? JSONValue.encoding(path.samples) {
                fields["samples"] = encoded
            }
            return .object(fields)
        }
        return (project, .object(["paths": .array(payload)]))
    }

    private func trackPath(
        url: URL,
        sourceRange: TimeRange,
        target: TrackingTarget
    ) async throws -> TrackingPath {
        do {
            return try await MotionTracker.track(
                assetURL: url,
                sourceRange: sourceRange,
                target: target,
                options: MotionTrackingOptions(
                    sampleInterval: 1.0 / 24.0,
                    maxSamples: 600,
                    analysisLongEdge: 640,
                    minimumConfidence: 0.3,
                    redetectFaces: true,
                    trackingLevel: .fast
                )
            )
        } catch {
            throw ToolError(.invariantViolation, "Tracking failed: \(error)")
        }
    }

    // MARK: - Lookup

    private func requireClip(_ id: ClipID) throws -> Clip {
        for sequence in project.sequences {
            for track in sequence.tracks {
                if let clip = track.clips.first(where: { $0.id == id }) {
                    return clip
                }
            }
        }
        throw ToolError(.notFound, "Clip \(id) not found.")
    }

    private func sequenceID(containing clipID: ClipID) -> SequenceID? {
        project.sequences.first { sequence in
            sequence.tracks.contains { track in
                track.clips.contains { $0.id == clipID }
            }
        }?.id
    }

    private func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    func mapError(_ error: any Error) -> ToolError {
        if let toolError = error as? ToolError {
            return toolError
        }
        if let modelError = error as? TimelineModelError {
            return ToolError(.invalidArgument, "Invalid value: \(modelError)")
        }
        if let editError = error as? TimelineEditError {
            switch editError {
            case let .clipNotFound(id):
                return ToolError(.notFound, "Clip \(id) not found.")
            case let .sequenceNotFound(id):
                return ToolError(.notFound, "Sequence \(id) not found.")
            case let .trackLocked(id):
                return ToolError(.invariantViolation, "Track \(id) is locked.")
            case let .invalidClip(modelError):
                return ToolError(.invariantViolation, "Model invariant failed: \(modelError)")
            default:
                return ToolError(.invariantViolation, "Edit failed: \(editError)")
            }
        }
        return ToolError(.internalError, "Unexpected failure: \(error)")
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length identifier_name redundant_sendable type_body_length
