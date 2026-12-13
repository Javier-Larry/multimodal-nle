@preconcurrency import AVFoundation
import Foundation
import TimelineCore

/// Technical facts about one media file. Kept separate from content analysis:
/// these come from AVFoundation, the transcript and scenes come from the
/// semantic sidecar.
public struct AssetFacts: Codable, Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let frameRate: Double
    public let hasAudio: Bool
    public let durationSeconds: Double

    public init(
        width: Int,
        height: Int,
        frameRate: Double,
        hasAudio: Bool,
        durationSeconds: Double
    ) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.hasAudio = hasAudio
        self.durationSeconds = durationSeconds
    }
}

public enum AssetPerceptionProbe {
    public static func inspect(url: URL) async throws -> AssetFacts {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        var width = 0
        var height = 0
        var frameRate = 0.0
        if let track = videoTracks.first {
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let transformed = size.applying(transform)
            width = Int(abs(transformed.width).rounded())
            height = Int(abs(transformed.height).rounded())
            frameRate = Double(try await track.load(.nominalFrameRate))
        }
        return AssetFacts(
            width: width,
            height: height,
            frameRate: frameRate,
            hasAudio: !audioTracks.isEmpty,
            durationSeconds: duration.seconds
        )
    }
}

/// Inputs the agent needs to reason about one asset before touching a timeline.
public struct AgentAsset: Sendable {
    public let id: AssetID
    public let url: URL
    public let label: String
    public let durationSeconds: Double
    public let analysis: SemanticAnalysis?
    public let facts: AssetFacts?

    public init(
        id: AssetID,
        url: URL,
        label: String,
        durationSeconds: Double,
        analysis: SemanticAnalysis? = nil,
        facts: AssetFacts? = nil
    ) {
        self.id = id
        self.url = url
        self.label = label
        self.durationSeconds = durationSeconds
        self.analysis = analysis
        self.facts = facts
    }
}

/// Deterministic digest of transcript, pauses, scenes, and technical quality.
///
/// The model gets exact seconds for speech lines and silences, so "cut the
/// pause after the first sentence" becomes a concrete range instead of a guess.
/// Everything here is computed locally; no model call is involved.
public enum MediaUnderstanding {
    public struct SpeechLine: Codable, Hashable, Sendable {
        public let startSeconds: Double
        public let endSeconds: Double
        public let text: String

        public init(startSeconds: Double, endSeconds: Double, text: String) {
            self.startSeconds = startSeconds
            self.endSeconds = endSeconds
            self.text = text
        }
    }

    public struct Silence: Codable, Hashable, Sendable {
        public let startSeconds: Double
        public let endSeconds: Double

        public var durationSeconds: Double {
            endSeconds - startSeconds
        }

        public init(startSeconds: Double, endSeconds: Double) {
            self.startSeconds = startSeconds
            self.endSeconds = endSeconds
        }
    }

    public struct AssetDigest: Codable, Hashable, Sendable {
        public let assetID: String
        public let label: String
        public let durationSeconds: Double
        public let speechLines: [SpeechLine]
        public let silences: [Silence]
        public let sceneTimes: [Double]
        public let speechCoverage: Double
        public let wordsPerMinute: Double
        public let width: Int?
        public let height: Int?
        public let frameRate: Double?
        public let hasAudio: Bool
        public let flags: [String]

        public var isUsable: Bool {
            durationSeconds >= 0.5
        }
    }

    public static func digest(_ asset: AgentAsset) -> AssetDigest {
        let analysis = asset.analysis
        let lines = (analysis?.transcript ?? []).map {
            SpeechLine(startSeconds: $0.start, endSeconds: $0.end, text: $0.text)
        }
        let duration = analysis?.duration ?? asset.durationSeconds
        let speechSeconds = lines.reduce(0) { $0 + max(0, $1.endSeconds - $1.startSeconds) }
        let units = lines.reduce(0) { $0 + spokenUnits($1.text) }
        return AssetDigest(
            assetID: asset.id.description,
            label: asset.label,
            durationSeconds: duration,
            speechLines: lines,
            silences: silences(in: lines, duration: duration),
            sceneTimes: (analysis?.scenes ?? []).map(\.start),
            speechCoverage: duration > 0 ? min(1, speechSeconds / duration) : 0,
            wordsPerMinute: speechSeconds > 0 ? Double(units) / speechSeconds * 60 : 0,
            width: asset.facts?.width,
            height: asset.facts?.height,
            frameRate: asset.facts?.frameRate,
            hasAudio: asset.facts?.hasAudio ?? !lines.isEmpty,
            flags: flags(asset, lines: lines, duration: duration)
        )
    }

    /// Gaps worth cutting: leading room tone, pauses between lines, trailing
    /// silence. Sub-threshold gaps are normal speech rhythm, not dead air.
    private static func silences(in lines: [SpeechLine], duration: Double) -> [Silence] {
        var silences: [Silence] = []
        let minimumGap = 0.35
        if let first = lines.first, first.startSeconds >= 0.5 {
            silences.append(Silence(startSeconds: 0, endSeconds: first.startSeconds))
        }
        for (left, right) in zip(lines, lines.dropFirst())
        where right.startSeconds - left.endSeconds >= minimumGap {
            silences.append(
                Silence(startSeconds: left.endSeconds, endSeconds: right.startSeconds)
            )
        }
        if let last = lines.last, duration - last.endSeconds >= 0.5 {
            silences.append(Silence(startSeconds: last.endSeconds, endSeconds: duration))
        }
        return silences
    }

    private static func flags(
        _ asset: AgentAsset,
        lines: [SpeechLine],
        duration: Double
    ) -> [String] {
        var flags: [String] = []
        if let hasAudio = asset.facts?.hasAudio, !hasAudio {
            flags.append("no_audio")
        }
        if let width = asset.facts?.width, width > 0, width < 1280 {
            flags.append("low_resolution")
        }
        if duration < 1.0 {
            flags.append("very_short")
        }
        if duration > 60 {
            flags.append("long_take")
        }
        if lines.isEmpty, asset.facts?.hasAudio == true {
            flags.append("no_speech")
        }
        return flags
    }

    /// CJK characters count once; Latin runs count as words. Whisper output in
    /// Chinese has no spaces, so counting spaces alone would report zero.
    static func spokenUnits(_ text: String) -> Int {
        var units = 0
        var inLatinRun = false
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value) {
                units += 1
                inLatinRun = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !inLatinRun {
                    units += 1
                    inLatinRun = true
                }
            } else {
                inLatinRun = false
            }
        }
        return units
    }

    /// Compact prompt text with a hard character budget, so a one-hour take
    /// cannot blow the context window. Long transcripts keep their first lines
    /// and report how many were omitted.
    public static func promptDigest(
        _ digests: [AssetDigest],
        maximumCharacters: Int = 4000
    ) -> String {
        var blocks: [String] = []
        var budget = maximumCharacters
        for digest in digests {
            let (block, spent) = digestBlock(digest, budget: budget)
            blocks.append(block)
            budget -= spent
        }
        return blocks.joined(separator: "\n")
    }

    private static func digestBlock(
        _ digest: AssetDigest,
        budget: Int
    ) -> (text: String, spent: Int) {
        var lines = [
            "\(digest.assetID) \"\(digest.label)\" \(format(digest.durationSeconds))s "
                + technical(digest)
        ]
        if !digest.flags.isEmpty {
            lines.append("  flags: \(digest.flags.joined(separator: ", "))")
        }
        if !digest.speechLines.isEmpty {
            lines.append(
                "  speech: \(format(digest.speechCoverage * 100))% at "
                    + "\(Int(digest.wordsPerMinute)) units/min"
            )
        }
        if !digest.silences.isEmpty {
            let gaps = digest.silences.prefix(8).map {
                "\(format($0.startSeconds))–\(format($0.endSeconds))"
            }
            lines.append("  pauses: \(gaps.joined(separator: ", "))")
        }
        if !digest.sceneTimes.isEmpty {
            let scenes = digest.sceneTimes.prefix(10).map(format)
            lines.append("  scenes: \(scenes.joined(separator: ", "))")
        }
        var remaining = budget
        var omitted = 0
        for line in digest.speechLines {
            let text = "  [\(format(line.startSeconds))–\(format(line.endSeconds))] "
                + line.text
            if remaining - text.count < 0 {
                omitted += 1
                continue
            }
            lines.append(text)
            remaining -= text.count
        }
        if omitted > 0 {
            lines.append("  ... \(omitted) more lines omitted")
        }
        let block = lines.joined(separator: "\n")
        return (block, max(0, budget - remaining))
    }

    private static func technical(_ digest: AssetDigest) -> String {
        var parts: [String] = []
        if let width = digest.width, let height = digest.height, width > 0 {
            parts.append("\(width)x\(height)")
        }
        if let frameRate = digest.frameRate, frameRate > 0 {
            parts.append(String(format: "%.2ffps", frameRate))
        }
        parts.append(digest.hasAudio ? "audio" : "silent")
        return parts.joined(separator: " ")
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
