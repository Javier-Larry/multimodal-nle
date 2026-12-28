import CoreText
import EditTools
import Foundation
import TimelineCore

/// A complete, editable look for text overlays. Values are normalized the same
/// way as `ClipText` (font size is a fraction of the render height), so a
/// subtitle stays legible in preview and in export.
///
/// The initializer sanitizes out-of-range values instead of throwing: styles
/// can arrive from an agent or a preset and must never break a whole cut.
public struct SubtitleStyle: Codable, Hashable, Sendable {
    public static let defaultFontName = "PingFangSC-Semibold"
    public static let fontSizeRange: ClosedRange<Double> = 0.02...0.4
    public static let strokeWidthRange: ClosedRange<Double> = 0...0.1

    public let fontName: String
    /// Fraction of the render height; `ClipText` accepts 0.02...0.4.
    public let fontSize: Double
    public let color: ClipColorRGB
    public let alignment: ClipTextAlignment
    public let strokeWidth: Double
    public let strokeColor: ClipColorRGB
    public let backgroundColor: ClipColorRGB?
    public let backgroundOpacity: Double
    /// Fraction of the render height, positive down. Lower third is positive.
    public let positionY: Double

    public init(
        fontName: String = SubtitleStyle.defaultFontName,
        fontSize: Double = 0.06,
        color: ClipColorRGB = .white,
        alignment: ClipTextAlignment = .center,
        strokeWidth: Double = 0.01,
        strokeColor: ClipColorRGB = .black,
        backgroundColor: ClipColorRGB? = nil,
        backgroundOpacity: Double = 0,
        positionY: Double = 0.36
    ) {
        self.fontName = Self.resolvedFontName(fontName)
        self.fontSize = fontSize.isFinite
            ? min(max(fontSize, Self.fontSizeRange.lowerBound), Self.fontSizeRange.upperBound)
            : 0.06
        self.color = color
        self.alignment = alignment
        self.strokeWidth = strokeWidth.isFinite
            ? min(max(strokeWidth, Self.strokeWidthRange.lowerBound), Self.strokeWidthRange.upperBound)
            : 0
        self.strokeColor = strokeColor
        self.backgroundColor = backgroundColor
        self.backgroundOpacity = backgroundOpacity.isFinite
            ? min(max(backgroundOpacity, 0), 1)
            : 0
        self.positionY = positionY.isFinite ? positionY : 0.36
    }

    /// Theme-derived subtitle presets. Every preset sits in the lower-third
    /// safe area (positive `positionY`) instead of blocking the centre of the
    /// picture, and each pairs size, weight and contrast steps so the caption
    /// belongs to the edit's style rather than one hardcoded white look.
    public static func style(for style: EditStyle) -> SubtitleStyle {
        switch style {
        case .cinematic:
            // Warm cream, restrained size, a thin dark edge and no box so the
            // frame keeps its cinematic texture.
            return SubtitleStyle(
                fontName: "PingFangSC-Semibold",
                fontSize: 0.064,
                color: rgb(0.98, 0.94, 0.86),
                alignment: .center,
                strokeWidth: 0.006,
                strokeColor: rgb(0.06, 0.05, 0.04),
                backgroundColor: nil,
                backgroundOpacity: 0,
                positionY: 0.37
            )
        case .energetic:
            // Bigger and bolder with a heavy black outline for fast cuts.
            return SubtitleStyle(
                fontName: "PingFangSC-Semibold",
                fontSize: 0.08,
                color: .white,
                alignment: .center,
                strokeWidth: 0.06,
                strokeColor: .black,
                backgroundColor: nil,
                backgroundOpacity: 0,
                positionY: 0.34
            )
        case .vlog:
            // Clean bright card: dark ink on a light pill, no outline.
            return SubtitleStyle(
                fontName: "PingFangSC-Semibold",
                fontSize: 0.066,
                color: rgb(0.09, 0.1, 0.12),
                alignment: .center,
                strokeWidth: 0,
                strokeColor: .black,
                backgroundColor: rgb(0.99, 0.985, 0.97),
                backgroundOpacity: 0.9,
                positionY: 0.36
            )
        case .documentary:
            // Restrained left-aligned lower third over a soft dark bar.
            return SubtitleStyle(
                fontName: "PingFangSC-Regular",
                fontSize: 0.054,
                color: rgb(0.95, 0.94, 0.9),
                alignment: .left,
                strokeWidth: 0.004,
                strokeColor: .black,
                backgroundColor: .black,
                backgroundOpacity: 0.32,
                positionY: 0.36
            )
        }
    }

    /// Whether a PostScript font name is installed on this Mac. Unknown names
    /// fall back to `defaultFontName` so a style can never request a font that
    /// the renderer would silently swap for an unrelated face.
    public static func isFontAvailable(_ name: String) -> Bool {
        availableFontNames.contains(name)
    }

    /// Trims and validates a requested PostScript name. Empty, overly long,
    /// control-character or unavailable names resolve to the default font.
    public static func resolvedFontName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200 else {
            return defaultFontName
        }
        let hasUnsafeScalar = trimmed.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
                || CharacterSet.newlines.contains($0)
        }
        guard !hasUnsafeScalar, isFontAvailable(trimmed) else {
            return defaultFontName
        }
        return trimmed
    }

    private static let availableFontNames: Set<String> = {
        let names = CTFontManagerCopyAvailablePostScriptNames() as NSArray
        return Set(names.compactMap { $0 as? String })
    }()

    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> ClipColorRGB {
        (try? ClipColorRGB(red: red, green: green, blue: blue)) ?? .white
    }

    private enum CodingKeys: String, CodingKey {
        case fontName = "font_name"
        case fontSize = "font_size"
        case color
        case alignment
        case strokeWidth = "stroke_width"
        case strokeColor = "stroke_color"
        case backgroundColor = "background_color"
        case backgroundOpacity = "background_opacity"
        case positionY = "position_y"
    }

    /// Decoding re-enters the sanitizing initializer; malformed numeric values
    /// are clamped instead of failing the whole template plan.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SubtitleStyle.style(for: .vlog)
        self.init(
            fontName: try container.decodeIfPresent(String.self, forKey: .fontName) ?? defaults.fontName,
            fontSize: try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? defaults.fontSize,
            color: try container.decodeIfPresent(ClipColorRGB.self, forKey: .color) ?? defaults.color,
            alignment: try container.decodeIfPresent(ClipTextAlignment.self, forKey: .alignment) ?? defaults.alignment,
            strokeWidth: try container.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? defaults.strokeWidth,
            strokeColor: try container.decodeIfPresent(ClipColorRGB.self, forKey: .strokeColor) ?? defaults.strokeColor,
            backgroundColor: try container.decodeIfPresent(ClipColorRGB.self, forKey: .backgroundColor),
            backgroundOpacity: try container.decodeIfPresent(Double.self, forKey: .backgroundOpacity)
                ?? defaults.backgroundOpacity,
            positionY: try container.decodeIfPresent(Double.self, forKey: .positionY) ?? defaults.positionY
        )
    }
}
