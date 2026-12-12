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
            speechCuts(from: request.analysis.transcript),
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
            visualRelevance: min(1, max(0, (meanCosine + 1) / 2)),
            meanCosine: meanCosine,
            overlayScores: overlays.scores
        )
    }

    // MARK: - Transcript

    private func speechCuts(
        from segments: [SemanticTranscriptSegment]
    ) -> [KeepCut] {
        var raw: [KeepCut] = []
        for segment in segments {
            raw.append(contentsOf: phraseCuts(for: segment))
        }
        var cuts: [KeepCut] = []
        var cursor = 0.0
        for cut in raw {
            guard !isFiller(cut.text) else { continue }
            var start = max(0, cut.start)
            if cursor > 0 {
                start = max(start, cursor + 0.02)
            }
            guard cut.end - start >= minimumSpeechSeconds else { continue }
            cuts.append(KeepCut(start: start, end: cut.end, text: cut.text))
            cursor = cut.end
        }
        return cuts
    }

    /// Whisper often returns one long segment for continuous speech. Split it
    /// into phrases at sentence punctuation or a real pause so each sentence
    /// can get its own B-roll.
    private func phraseCuts(
        for segment: SemanticTranscriptSegment
    ) -> [KeepCut] {
        let words = segment.words
        guard !words.isEmpty else {
            return [
                KeepCut(
                    start: segment.start,
                    end: segment.end,
                    text: simplified(segment.text)
                )
            ]
        }
        var cuts: [KeepCut] = []
        var current: [SemanticWord] = []
        var previousEnd = words[0].start
        for word in words {
            if !current.isEmpty, word.start - previousEnd > 0.35 {
                cuts.append(cut(from: current))
                current = []
            }
            current.append(word)
            if endsSentence(word.text) {
                cuts.append(cut(from: current))
                current = []
            }
            previousEnd = word.end
        }
        if !current.isEmpty {
            cuts.append(cut(from: current))
        }
        return cuts
    }

    private func cut(from words: [SemanticWord]) -> KeepCut {
        let start = (words.first?.start ?? 0) - 0.05
        let end = (words.last?.end ?? 0) + 0.08
        let text = simplified(words.map(\.text).joined())
        return KeepCut(start: max(0, start), end: end, text: text)
    }

    /// Whisper-small often emits Traditional Chinese for Mandarin audio. The
    /// UI and the CLIP text encoder both prefer Simplified, so normalize here
    /// with the built-in ICU transform instead of adding a converter dependency.
    private func simplified(_ text: String) -> String {
        let transform = StringTransform("Traditional-Simplified")
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    private func endsSentence(_ text: String) -> Bool {
        text.contains { "。！？!?；;".contains($0) }
    }

    private func isFiller(_ text: String) -> Bool {
        let meaningful = text.filter { character in
            !character.isWhitespace
                && !character.isPunctuation
                && !character.isSymbol
        }
        let fillerOnly = Set("嗯啊呃额哦呀吧呢嘛")
        let remainder = meaningful.filter { !fillerOnly.contains($0) }
        return remainder.isEmpty
    }

    private func trimmed(
        _ cuts: [KeepCut],
        targetSeconds: Double?
    ) -> [KeepCut] {
        guard let targetSeconds, targetSeconds > 0 else { return cuts }
        var kept: [KeepCut] = []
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
                KeepCut(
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
        cuts: [KeepCut],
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

struct KeepCut {
    let start: Double
    let end: Double
    let text: String
}
