import Foundation

extension EditFinding.Code {
    /// Findings that come from text layout; they are what `requireCleanText`
    /// gates on.
    public var isTextLayout: Bool {
        switch self {
        case .textReadingSpeed, .textOverlap, .textOverflow, .textUnsafe:
            true
        case .jumpCut, .flashFrame, .lateHook:
            false
        }
    }
}

/// Estimates how much of the frame a text clip covers, without rendering.
///
/// Font size is a fraction of the frame height, so one full-width (CJK)
/// character is `fontSize / aspectRatio` of the frame width. The estimate is
/// deliberately simple: it only has to be right about whether a line fits.
enum TextLayout {
    struct Box {
        /// Fraction of the frame width taken by the widest line.
        let width: Double
        /// Fraction of the frame height taken by all lines.
        let height: Double
    }

    static let lineHeight = 1.2

    static func box(content: String, fontSize: Double, aspectRatio: Double) -> Box {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        let widest = lines.map { width(inEm: String($0)) }.max() ?? 0
        let safeAspect = aspectRatio > 0 ? aspectRatio : 16.0 / 9.0
        return Box(
            width: widest * fontSize / safeAspect,
            height: Double(lines.count) * fontSize * lineHeight
        )
    }

    /// Reading units: one per full-width character, half per Latin letter.
    static func readingUnits(_ text: String) -> Double {
        text.unicodeScalars.reduce(0) { total, scalar in
            total + width(inEm: scalar)
        }
    }

    private static func width(inEm line: String) -> Double {
        line.unicodeScalars.reduce(0) { $0 + width(inEm: $1) }
    }

    private static func width(inEm scalar: Unicode.Scalar) -> Double {
        if scalar.properties.isWhitespace {
            return 0.3
        }
        if scalar.value >= 0x1_F000 {
            return 1
        }
        switch scalar.value {
        case 0x2E80...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFE30...0xFE4F,
             0xFF00...0xFF60:
            return 1
        default:
            return 0.55
        }
    }
}
