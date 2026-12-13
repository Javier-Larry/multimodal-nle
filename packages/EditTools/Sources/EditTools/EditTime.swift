import Foundation
import TimelineCore

/// Exact conversions kept in one place so scoring never invents a second time
/// representation. `RationalTime` stays the only timeline time type.
public enum EditTime {
    public static func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    public static func time(
        seconds: Double,
        denominator: Int64 = 44100
    ) -> RationalTime? {
        guard seconds.isFinite, denominator > 0 else { return nil }
        let scaled = seconds * Double(denominator)
        guard scaled.isFinite, abs(scaled) < 9e15 else { return nil }
        return try? RationalTime(num: Int64(scaled.rounded()), den: denominator)
    }
}
