import Foundation
import TimelineCore

/// Average linear-ish RGB of a rendered frame, in 0...1 display values.
public struct ShotColorStats: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var luma: Double {
        red * 0.2126 + green * 0.7152 + blue * 0.0722
    }
}

/// Cheap, deterministic shot matching: lift exposure toward the target luma
/// and scale each channel toward the target color. This is not a learned color
/// transfer; it is a bounded grade the user can keep editing.
public enum ShotMatcher {
    public static func match(
        _ source: ShotColorStats,
        to target: ShotColorStats,
        base: ClipColorGrade = .identity,
        maximumGain: Double = 1.5
    ) throws -> ClipColorGrade {
        guard source.luma > 0.001, target.luma > 0.001 else {
            return base
        }
        let sourceLuma = source.luma
        let targetLuma = target.luma
        let exposure = clamp(
            log2(targetLuma / sourceLuma),
            -1.5...1.5
        )
        func ratio(_ source: Double, _ target: Double) -> Double {
            let sourceBalance = source / sourceLuma
            let targetBalance = target / targetLuma
            return clamp(
                targetBalance / max(sourceBalance, 0.001),
                1 / maximumGain...maximumGain
            )
        }
        let gain = try ColorGradeRGB(
            red: clamp(
                base.gain.red * ratio(source.red, target.red),
                0...4
            ),
            green: clamp(
                base.gain.green * ratio(source.green, target.green),
                0...4
            ),
            blue: clamp(
                base.gain.blue * ratio(source.blue, target.blue),
                0...4
            )
        )
        return try ClipColorGrade(
            exposure: clamp(base.exposure + exposure, -4...4),
            contrast: base.contrast,
            saturation: base.saturation,
            temperature: base.temperature,
            tint: base.tint,
            lift: base.lift,
            gamma: base.gamma,
            gain: gain
        )
    }

    private static func clamp(
        _ value: Double,
        _ range: ClosedRange<Double>
    ) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
