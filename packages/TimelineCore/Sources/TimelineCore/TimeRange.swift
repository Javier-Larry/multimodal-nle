/// Errors raised while constructing or decoding a `TimeRange`.
public enum TimeRangeError: Error, Equatable, Sendable {
    /// `start` was after `end`.
    case negativeDuration
    /// `end - start` cannot be represented as a `RationalTime`.
    case overflow
}

/// A half-open time range `[start, end)`.
///
/// The duration is computed once at initialization so callers never have to
/// handle an overflow after the range has been accepted.
public struct TimeRange: Hashable, Sendable, Codable {
    public let start: RationalTime
    public let end: RationalTime
    public let duration: RationalTime

    public init(start: RationalTime, end: RationalTime) throws(TimeRangeError) {
        guard start <= end else {
            throw .negativeDuration
        }

        self.start = start
        self.end = end
        do {
            self.duration = try end - start
        } catch {
            throw .overflow
        }
    }

    public var isEmpty: Bool {
        duration == .zero
    }

    public func contains(_ time: RationalTime) -> Bool {
        start <= time && time < end
    }

    private enum CodingKeys: String, CodingKey {
        case start
        case end
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let start = try container.decode(RationalTime.self, forKey: .start)
        let end = try container.decode(RationalTime.self, forKey: .end)
        do {
            try self.init(start: start, end: end)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .end,
                in: container,
                debugDescription: "Invalid time range: \(error)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(start, forKey: .start)
        try container.encode(end, forKey: .end)
    }
}
