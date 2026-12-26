import EditTools
import Foundation
import TimelineCore

/// Everything a narrative plan needs from the caller except the media catalog.
public struct NarrativePlanningRequest: Sendable {
    public let title: String
    public let talkAssetID: AssetID
    public let analysis: SemanticAnalysis
    public let targetDuration: RationalTime?

    public init(
        title: String,
        talkAssetID: AssetID,
        analysis: SemanticAnalysis,
        targetDuration: RationalTime?
    ) {
        self.title = title
        self.talkAssetID = talkAssetID
        self.analysis = analysis
        self.targetDuration = targetDuration
    }
}

/// Transcript-driven rough cut: drop fillers and pauses, then place contextual
/// B-roll from visual search on top.
public struct NarrativePlanner: Sendable {
    public var minimumSpeechSeconds: Double
    public var minimumOverlaySeconds: Double
    public var maximumOverlaySeconds: Double

    public init(
        minimumSpeechSeconds: Double = 0.3,
        minimumOverlaySeconds: Double = 0.8,
        maximumOverlaySeconds: Double = 4.0
    ) {
        self.minimumSpeechSeconds = minimumSpeechSeconds
        self.minimumOverlaySeconds = minimumOverlaySeconds
        self.maximumOverlaySeconds = maximumOverlaySeconds
    }

    public func plan(
        request: NarrativePlanningRequest,
        catalog: MediaCatalog,
        search: (String) throws -> [SemanticMatch]
    ) throws -> NarrativePlan {
        let targetSeconds = request.targetDuration.map(EditTime.seconds)
        let cuts = trimmed(
            SpeechCutter.cuts(
                from: request.analysis.transcript,
                minimumSeconds: minimumSpeechSeconds
            ),
            targetSeconds: targetSeconds
        )
        guard !cuts.isEmpty else {
            throw NarrativeError.noSpeech
        }
        let speech = try speechClips(
            cuts: cuts,
            assetID: request.talkAssetID
        )
        let overlays = try overlayClips(
            speech: speech,
            talkAssetID: request.talkAssetID,
            catalog: catalog,
            search: search
        )
        let denominator = speech.filter {
            EditTime.seconds($0.destRange.duration) >= minimumOverlaySeconds
        }.count
        let coverage = denominator > 0
            ? Double(overlays.clips.count) / Double(denominator)
            : 0
        let meanCosine = overlays.scores.isEmpty
            ? 0
            : overlays.scores.reduce(0, +) / Double(overlays.scores.count)
        return NarrativePlan(
            title: request.title,
            talkAssetID: request.talkAssetID,
            speech: speech,
            overlays: overlays.clips,
            totalDuration: speech.last?.destRange.end ?? .zero,
            transcriptCoverage: min(1, max(0, coverage)),
            visualRelevance: SemanticRelevanceEvaluator.relevance(meanCosine: meanCosine),
            meanCosine: meanCosine,
            overlayScores: overlays.scores
        )
    }

    // MARK: - Transcript

    private func trimmed(
        _ cuts: [SpeechSegment],
        targetSeconds: Double?
    ) -> [SpeechSegment] {
        guard let targetSeconds, targetSeconds > 0 else { return cuts }
        var kept: [SpeechSegment] = []
        var total = 0.0
        for cut in cuts {
            let available = targetSeconds - total
            guard available >= minimumSpeechSeconds else { break }
            let duration = cut.end - cut.start
            if duration <= available {
                kept.append(cut)
                total += duration
                continue
            }
            kept.append(
                SpeechSegment(
                    start: cut.start,
                    end: cut.start + available,
                    text: cut.text
                )
            )
            break
        }
        return kept
    }

    private func speechClips(
        cuts: [SpeechSegment],
        assetID: AssetID
    ) throws -> [NarrativeClip] {
        var clips: [NarrativeClip] = []
        var cursor = RationalTime.zero
        for cut in cuts {
            guard let start = EditTime.time(seconds: cut.start),
                  let duration = EditTime.time(seconds: cut.end - cut.start) else {
                throw NarrativeError.invalidTime
            }
            let end = try adding(start, duration)
            let destEnd = try adding(cursor, duration)
            let sourceRange = try TimeRange(start: start, end: end)
            let destRange = try TimeRange(start: cursor, end: destEnd)
            clips.append(
                NarrativeClip(
                    assetID: assetID,
                    sourceRange: sourceRange,
                    destRange: destRange,
                    label: cut.text
                )
            )
            cursor = destEnd
        }
        return clips
    }

    func adding(
        _ lhs: RationalTime,
        _ rhs: RationalTime
    ) throws -> RationalTime {
        do {
            return try lhs + rhs
        } catch {
            throw NarrativeError.invalidTime
        }
    }
}
