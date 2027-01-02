import Foundation
import TimelineCore

/// Motion vocabulary for word-by-word caption clips. Each case maps to a
/// deterministic `ClipAnimation` built by `WordCaptionTemplate.animation(for:)`;
/// the raw value is the stable token exposed to tools and JSON.
public enum WordCaptionTemplate: String, CaseIterable, Codable, Hashable, Sendable {
    /// Scale overshoot with a quick opacity reveal.
    case pop
    /// Opacity wipe with a short left-to-right drift.
    case typewriter
    /// Same-word emphasis: a dimmed word lights up and settles its scale.
    case karaoke
    /// Vertical bounce with a squash-and-stretch scale.
    case bounce
    /// Opacity-only fade, safe for transforms that do not animate position.
    case fade

    public var displayName: String {
        switch self {
        case .pop:
            return "弹入"
        case .typewriter:
            return "打字机"
        case .karaoke:
            return "卡拉OK"
        case .bounce:
            return "弹跳"
        case .fade:
            return "淡入"
        }
    }
}

/// A single word timing in seconds, decoupled from the semantic sidecar so
/// callers can plan captions from any transcript source.
public struct WordTiming: Codable, Hashable, Sendable {
    public let text: String
    public let startSeconds: Double
    public let endSeconds: Double

    public init(text: String, startSeconds: Double, endSeconds: Double) {
        self.text = text
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
    }

    /// Reads the destination timings of a timeline word (already remapped
    /// through trims and speed changes by the transcript service).
    public init(_ word: TimelineWord) {
        let start = word.destinationStart
        let end = word.destinationEnd
        self.init(
            text: word.text,
            startSeconds: start.den > 0 ? Double(start.num) / Double(start.den) : 0,
            endSeconds: end.den > 0 ? Double(end.num) / Double(end.den) : 0
        )
    }
}

/// One caption piece placed on the timeline. `destRange` is always non-empty,
/// sorted and non-overlapping when produced by `WordCaptionPlanner`.
public struct WordCaptionPiece: Codable, Hashable, Sendable, Identifiable {
    public let text: String
    public let destRange: TimeRange
    /// Index of the first source word in the planner input, stable for
    /// selecting or restyling a piece later.
    public let wordIndex: Int
    public let template: WordCaptionTemplate

    public init(
        text: String,
        destRange: TimeRange,
        wordIndex: Int,
        template: WordCaptionTemplate
    ) {
        self.text = text
        self.destRange = destRange
        self.wordIndex = wordIndex
        self.template = template
    }

    public var id: String {
        let start = destRange.start
        return "\(template.rawValue)-\(wordIndex)-\(start.num)/\(start.den)"
    }
}

/// Grouping and grid options for `WordCaptionPlanner`. All values are clamped
/// into safe ranges so decoded or tool-supplied options cannot stall planning.
public struct WordCaptionOptions: Codable, Hashable, Sendable {
    public static let maxWordsPerLineRange = 1...8
    public static let minimumDurationRange = 0.0...10.0
    public static let denominatorRange: ClosedRange<Int64> = 1...1_000_000

    /// Maximum adjacent words merged into one caption piece. Defaults to one
    /// word per piece; set two or more for short grouped captions.
    public var maxWordsPerLine: Int
    /// Floor for every piece duration, so zero-length source words still
    /// yield a renderable clip.
    public var minimumDurationSeconds: Double
    /// Shared rational grid (ticks per second) for planned times.
    public var denominator: Int64

    public init(
        maxWordsPerLine: Int = 1,
        minimumDurationSeconds: Double = 0.05,
        denominator: Int64 = 1_000
    ) {
        self.maxWordsPerLine = Self.maxWordsPerLineRange.contains(maxWordsPerLine)
            ? maxWordsPerLine
            : (maxWordsPerLine < Self.maxWordsPerLineRange.lowerBound
                ? Self.maxWordsPerLineRange.lowerBound
                : Self.maxWordsPerLineRange.upperBound)
        self.minimumDurationSeconds = minimumDurationSeconds.isFinite
            ? min(max(minimumDurationSeconds, Self.minimumDurationRange.lowerBound),
                  Self.minimumDurationRange.upperBound)
            : 0.05
        self.denominator = min(max(denominator, Self.denominatorRange.lowerBound),
                               Self.denominatorRange.upperBound)
    }

    public static let `default` = WordCaptionOptions()

    /// Re-clamps stored values, covering values that arrived through decoding.
    var resolved: WordCaptionOptions {
        WordCaptionOptions(
            maxWordsPerLine: maxWordsPerLine,
            minimumDurationSeconds: minimumDurationSeconds,
            denominator: denominator
        )
    }

    /// Minimum piece duration expressed in whole ticks of `denominator`.
    var minimumDuration: RationalTime {
        let resolved = resolved
        let rawTicks = (resolved.minimumDurationSeconds * Double(resolved.denominator)).rounded(.up)
        let ticks = max(1, Int64(min(rawTicks, Double(Int32.max))))
        // Denominator is clamped positive, so this cannot fail in practice.
        return (try? RationalTime(num: ticks, den: resolved.denominator)) ?? .zero
    }
}
