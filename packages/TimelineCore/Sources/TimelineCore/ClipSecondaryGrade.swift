import Foundation

/// A bounded secondary grade selected by an HSL colour qualifier.
///
/// The qualifier measures the clip's pre-grade colour: hue is a circular
/// 0...1 wheel, saturation and luminance are 0...1 ranges. The `grade` is
/// applied only where the qualifier selects, optionally inverted, matching how
/// an HSL qualifier isolates a subject for a separate correction.
public struct ClipSecondaryGrade: Hashable, Sendable, Codable {
    /// Hue centre on the 0...1 colour wheel (wraps around at 1).
    public let hueCenter: Double
    /// Half-width of the accepted hue band in wheel units (0...0.5).
    public let hueWidth: Double
    /// Feather added to every qualifier edge (0...0.25).
    public let softness: Double
    public let saturationLow: Double
    public let saturationHigh: Double
    public let luminanceLow: Double
    public let luminanceHigh: Double
    public let invert: Bool
    public let grade: ClipColorGrade

    public init(
        hueCenter: Double,
        hueWidth: Double,
        softness: Double = 0.05,
        saturationLow: Double = 0,
        saturationHigh: Double = 1,
        luminanceLow: Double = 0,
        luminanceHigh: Double = 1,
        invert: Bool = false,
        grade: ClipColorGrade
    ) throws(TimelineModelError) {
        guard
            hueCenter.isFinite, (0...1).contains(hueCenter),
            hueWidth.isFinite, (0...0.5).contains(hueWidth),
            softness.isFinite, (0...0.25).contains(softness),
            saturationLow.isFinite, saturationHigh.isFinite,
            (0...1).contains(saturationLow), (0...1).contains(saturationHigh),
            saturationLow <= saturationHigh,
            luminanceLow.isFinite, luminanceHigh.isFinite,
            (0...1).contains(luminanceLow), (0...1).contains(luminanceHigh),
            luminanceLow <= luminanceHigh
        else {
            throw .invalidColor
        }
        self.hueCenter = hueCenter
        self.hueWidth = hueWidth
        self.softness = softness
        self.saturationLow = saturationLow
        self.saturationHigh = saturationHigh
        self.luminanceLow = luminanceLow
        self.luminanceHigh = luminanceHigh
        self.invert = invert
        self.grade = grade
    }

    private enum CodingKeys: String, CodingKey {
        case hueCenter
        case hueWidth
        case softness
        case saturationLow
        case saturationHigh
        case luminanceLow
        case luminanceHigh
        case invert
        case grade
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                hueCenter: container.decode(Double.self, forKey: .hueCenter),
                hueWidth: container.decode(Double.self, forKey: .hueWidth),
                softness: container.decodeIfPresent(Double.self, forKey: .softness) ?? 0.05,
                saturationLow: container.decodeIfPresent(Double.self, forKey: .saturationLow) ?? 0,
                saturationHigh: container.decodeIfPresent(Double.self, forKey: .saturationHigh) ?? 1,
                luminanceLow: container.decodeIfPresent(Double.self, forKey: .luminanceLow) ?? 0,
                luminanceHigh: container.decodeIfPresent(Double.self, forKey: .luminanceHigh) ?? 1,
                invert: container.decodeIfPresent(Bool.self, forKey: .invert) ?? false,
                grade: container.decode(ClipColorGrade.self, forKey: .grade)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .hueCenter,
                in: container,
                debugDescription: "Invalid secondary grade: \(error)"
            )
        }
    }
}
