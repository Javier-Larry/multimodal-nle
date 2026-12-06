/// Errors raised while constructing or operating on `RationalTime`.
public enum RationalTimeError: Error, Equatable, Sendable {
    /// The denominator must be strictly positive.
    case nonPositiveDenominator(Int64)
    /// The exact result cannot be represented as `Int64` numerator/denominator.
    case overflow
}

/// An exact rational timestamp.
///
/// Invariants: `den > 0`, `num` and `den` are coprime, and zero is `0/1`.
/// Arithmetic throws on intermediate or result overflow instead of trapping.
/// This is the only time representation allowed in L1.
public struct RationalTime: Hashable, Sendable, Comparable, Codable {
    public let num: Int64
    public let den: Int64

    public static let zero = RationalTime(normalizedNum: 0, normalizedDen: 1)

    /// Creates a normalized timestamp.
    ///
    /// - Throws: `.nonPositiveDenominator` when `den <= 0`.
    public init(num: Int64, den: Int64) throws(RationalTimeError) {
        guard den > 0 else {
            throw .nonPositiveDenominator(den)
        }
        self = try Self.normalized(num: num, den: den)
    }

    /// Internal initializer for values that are already normalized.
    private init(normalizedNum: Int64, normalizedDen: Int64) {
        self.num = normalizedNum
        self.den = normalizedDen
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        // Cross products can exceed Int64 even when both values fit, so compare
        // the full 128-bit products. This must not throw because `Comparable`
        // is used by every range check.
        WideProduct(lhs.num, rhs.den) < WideProduct(rhs.num, lhs.den)
    }

    public static func + (lhs: Self, rhs: Self) throws(RationalTimeError) -> Self {
        try adding(lhs, rhs, negatingRightHandSide: false)
    }

    public static func - (lhs: Self, rhs: Self) throws(RationalTimeError) -> Self {
        try adding(lhs, rhs, negatingRightHandSide: true)
    }

    public static prefix func - (value: Self) throws(RationalTimeError) -> Self {
        // A normalized Int64.min numerator always overflows when negated: its
        // magnitude cannot fit in Int64 and it is coprime to the denominator.
        guard value.num != Int64.min else {
            throw .overflow
        }
        return RationalTime(normalizedNum: -value.num, normalizedDen: value.den)
    }

    private static func adding(
        _ lhs: Self,
        _ rhs: Self,
        negatingRightHandSide: Bool
    ) throws(RationalTimeError) -> Self {
        // Reduce by gcd(denominators) before multiplying so the common
        // denominator is the lcm, not the potentially larger product.
        let commonDivisor = gcd(UInt64(lhs.den), UInt64(rhs.den))
        let lhsDen = lhs.den / Int64(commonDivisor)
        let rhsDen = rhs.den / Int64(commonDivisor)

        let (lhsProduct, lhsOverflow) = lhs.num.multipliedReportingOverflow(by: rhsDen)
        guard !lhsOverflow else {
            throw .overflow
        }

        let (rhsProduct, rhsOverflow) = rhs.num.multipliedReportingOverflow(by: lhsDen)
        guard !rhsOverflow else {
            throw .overflow
        }

        let numerator: Int64
        if negatingRightHandSide {
            let (difference, overflow) = lhsProduct.subtractingReportingOverflow(rhsProduct)
            guard !overflow else {
                throw .overflow
            }
            numerator = difference
        } else {
            let (sum, overflow) = lhsProduct.addingReportingOverflow(rhsProduct)
            guard !overflow else {
                throw .overflow
            }
            numerator = sum
        }

        let (denominator, denominatorOverflow) = lhsDen.multipliedReportingOverflow(by: rhs.den)
        guard !denominatorOverflow else {
            throw .overflow
        }

        return try normalized(num: numerator, den: denominator)
    }

    private static func normalized(num: Int64, den: Int64) throws(RationalTimeError) -> Self {
        let divisor = gcd(num.magnitude, UInt64(den))
        let reducedNum = num / Int64(divisor)
        let reducedDen = den / Int64(divisor)
        return RationalTime(normalizedNum: reducedNum, normalizedDen: reducedDen)
    }

    private static func gcd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        var left = lhs
        var right = rhs
        while right != 0 {
            let remainder = left % right
            left = right
            right = remainder
        }
        return left
    }

    private enum CodingKeys: String, CodingKey {
        case num
        case den
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let num = try container.decode(Int64.self, forKey: .num)
        let den = try container.decode(Int64.self, forKey: .den)
        do {
            self = try RationalTime(num: num, den: den)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .den,
                in: container,
                debugDescription: "Invalid rational time: \(error)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(num, forKey: .num)
        try container.encode(den, forKey: .den)
    }
}

/// Exact signed product of two `Int64` values, stored as sign and magnitude.
/// Used only where a 64-bit result may overflow but ordering stays meaningful.
private struct WideProduct: Comparable {
    private let isNegative: Bool
    private let high: UInt64
    private let low: UInt64

    init(_ lhs: Int64, _ rhs: Int64) {
        let (high, low) = lhs.magnitude.multipliedFullWidth(by: rhs.magnitude)
        self.high = high
        self.low = low
        // Canonicalize negative zero so equality and ordering are stable.
        self.isNegative = (high != 0 || low != 0) && ((lhs < 0) != (rhs < 0))
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.isNegative != rhs.isNegative {
            return lhs.isNegative
        }
        if lhs.high != rhs.high {
            return lhs.isNegative ? lhs.high > rhs.high : lhs.high < rhs.high
        }
        if lhs.low != rhs.low {
            return lhs.isNegative ? lhs.low > rhs.low : lhs.low < rhs.low
        }
        return false
    }
}
