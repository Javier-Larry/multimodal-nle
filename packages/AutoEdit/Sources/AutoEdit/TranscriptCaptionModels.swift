import EditTools
import Foundation
import TimelineCore

/// Where a caption sits vertically. Resolved into `ClipTransform.positionY`
/// (fraction of render height, positive down) by `TranscriptCaptionStyle`.
public enum TranscriptCaptionAnchor: String, Codable, Hashable, Sendable {
    case bottomCenter
    case center
    case topCenter
}

/// Caption look as data: anchor plus the shared `SubtitleStyle` (font, size,
/// color, stroke, background) in the normalized `ClipText` coordinate space.
/// The default is a bottom-center lower-third caption with a dark backing box
/// so it stays readable over arbitrary footage.
public struct TranscriptCaptionStyle: Codable, Hashable, Sendable {
    public var anchor: TranscriptCaptionAnchor
    public var subtitle: SubtitleStyle

    public static let `default` = TranscriptCaptionStyle(
        anchor: .bottomCenter,
        subtitle: SubtitleStyle(
            fontName: SubtitleStyle.defaultFontName,
            fontSize: 0.06,
            color: .white,
            alignment: .center,
            strokeWidth: 0.01,
            strokeColor: .black,
            backgroundColor: .black,
            backgroundOpacity: 0.45,
            positionY: 0.36
        )
    )

    public init(anchor: TranscriptCaptionAnchor = .bottomCenter, subtitle: SubtitleStyle) {
        self.anchor = anchor
        self.subtitle = subtitle
    }

    /// Resolved vertical placement: bottom-center uses the positive magnitude
    /// of `subtitle.positionY` (default 0.36), center is zero, top-center is its
    /// negative. `positionY` is positive down like `SubtitleStyle`.
    public var positionY: Double {
        let magnitude = abs(subtitle.positionY) > 0 ? abs(subtitle.positionY) : 0.36
        switch anchor {
        case .bottomCenter:
            return magnitude
        case .center:
            return 0
        case .topCenter:
            return -magnitude
        }
    }

    /// The subtitle style with `positionY` replaced by the resolved anchor
    /// placement, so `TemplateCompiler` and `SubtitleBuilder` agree on layout.
    public var resolvedSubtitle: SubtitleStyle {
        SubtitleStyle(
            fontName: subtitle.fontName,
            fontSize: subtitle.fontSize,
            color: subtitle.color,
            alignment: subtitle.alignment,
            strokeWidth: subtitle.strokeWidth,
            strokeColor: subtitle.strokeColor,
            backgroundColor: subtitle.backgroundColor,
            backgroundOpacity: subtitle.backgroundOpacity,
            positionY: positionY
        )
    }
}

/// Tunables for caption line splitting. Limits are applied greedily at word
/// boundaries so a caption never cuts a word in half unless the word alone
/// exceeds `maxCharacters` (then `SubtitleBuilder.chunks` splits the text).
public struct TranscriptCaptionOptions: Hashable, Sendable {
    /// Maximum characters per caption line. Clamped to at least 1.
    public var maxCharacters: Int
    /// Maximum line duration in seconds; nil or non-positive disables the cap.
    public var maxDurationSeconds: Double?
    /// A silence longer than this between two words starts a new caption.
    /// nil or negative disables gap splitting.
    public var maxWordGapSeconds: Double?
    /// End the line after words that finish a sentence or clause.
    public var breakAfterPunctuation: Bool
    public var punctuation: String

    public static let `default` = TranscriptCaptionOptions()

    public init(
        maxCharacters: Int = SubtitleBuilder.defaultMaxCharacters,
        maxDurationSeconds: Double? = 4.0,
        maxWordGapSeconds: Double? = 0.8,
        breakAfterPunctuation: Bool = true,
        punctuation: String = "。！？.!?…；;"
    ) {
        self.maxCharacters = max(1, maxCharacters)
        self.maxDurationSeconds = maxDurationSeconds
        self.maxWordGapSeconds = maxWordGapSeconds
        self.breakAfterPunctuation = breakAfterPunctuation
        self.punctuation = punctuation
    }
}

/// One readable caption line built from word-accurate destination times.
public struct TranscriptCaption: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let text: String
    public let destinationRange: TimeRange
    /// Words covered by this caption in transcript order. A single overlong
    /// word split by `SubtitleBuilder.chunks` is shared by its pieces.
    public let words: [TimelineWord]
    /// Resolved vertical placement, positive down.
    public let positionY: Double
    /// Resolved subtitle look; `positionY` already equals the caption's.
    public let style: SubtitleStyle

    public init(
        id: String,
        text: String,
        destinationRange: TimeRange,
        words: [TimelineWord],
        positionY: Double,
        style: SubtitleStyle
    ) {
        self.id = id
        self.text = text
        self.destinationRange = destinationRange
        self.words = words
        self.positionY = positionY
        self.style = style
    }

    public var wordIDs: [String] {
        words.map(\.id)
    }

    public var durationSeconds: Double {
        EditTime.seconds(destinationRange.duration)
    }

    /// Descriptor understood by `TemplateCompiler`'s text track compiler.
    public var templateTextClip: TemplateTextClip {
        TemplateTextClip(
            content: text,
            destRange: destinationRange,
            role: .subtitle,
            entrance: .fade,
            style: style
        )
    }
}
