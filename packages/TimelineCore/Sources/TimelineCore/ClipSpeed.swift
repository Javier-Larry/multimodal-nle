/// A constant playback rate for a clip.
///
/// The rate is an exact positive fraction, so `2x` halves the destination
/// duration without rounding. Reverse and freeze are deliberately not
/// represented: those need a different source-time mapping and arrive with
/// time remapping later.
public struct ClipSpeed: Hashable, Sendable, Codable {
    public let num: Int64
    public let den: Int64

    public static let normal = ClipSpeed(normalizedNum: 1, normalizedDen: 1)

    public init(num: Int64, den: Int64) throws(TimelineModelError) {
        guard num > 0, den > 0 else {
            throw .invalidSpeed
        }
        let divisor = gcd(num.magnitude, den.magnitude)
        self.init(
            normalizedNum: num / Int64(divisor),
            normalizedDen: den / Int64(divisor)
        )
    }

    private init(normalizedNum: Int64, normalizedDen: Int64) {
        self.num = normalizedNum
        self.den = normalizedDen
    }

    public var isNormal: Bool { self == .normal }

    /// Converts a source duration into the time it occupies on the timeline.
    public func destinationDuration(
        forSource source: RationalTime
    ) throws(TimelineModelError) -> RationalTime {
        try Self.scale(source, numerator: den, denominator: num)
    }

    /// Converts a timeline duration into the source media it consumes.
    public func sourceDuration(
        forDestination destination: RationalTime
    ) throws(TimelineModelError) -> RationalTime {
        try Self.scale(destination, numerator: num, denominator: den)
    }

    private static func scale(
        _ time: RationalTime,
        numerator: Int64,
        denominator: Int64
    ) throws(TimelineModelError) -> RationalTime {
        // Reduce cross factors before multiplying so ordinary rates cannot
        // overflow even when the source range uses a large timescale.
        let timeGCD = gcd(time.num.magnitude, denominator.magnitude)
        let rateGCD = gcd(numerator.magnitude, UInt64(time.den))
        let scaledNum = time.num / Int64(timeGCD)
        let scaledDen = time.den / Int64(rateGCD)
        let rateNum = numerator / Int64(rateGCD)
        let rateDen = denominator / Int64(timeGCD)

        let (finalNum, numOverflow) = scaledNum.multipliedReportingOverflow(by: rateNum)
        let (finalDen, denOverflow) = scaledDen.multipliedReportingOverflow(by: rateDen)
        guard !numOverflow, !denOverflow else {
            throw .invalidSpeed
        }
        do {
            return try RationalTime(num: finalNum, den: finalDen)
        } catch {
            throw .invalidSpeed
        }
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
            try self.init(num: num, den: den)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .den,
                in: container,
                debugDescription: "Invalid clip speed: \(error)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(num, forKey: .num)
        try container.encode(den, forKey: .den)
    }
}

private func gcd(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
    var left = lhs
    var right = rhs
    while right != 0 {
        let remainder = left % right
        left = right
        right = remainder
    }
    return left
}
