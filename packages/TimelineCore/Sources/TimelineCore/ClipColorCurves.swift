// swiftlint:disable identifier_name inclusive_language
import Foundation

/// One normalized control point on a tone curve. Curves are piecewise linear
/// between points, which keeps L1 and the shader numerically identical without
/// fitting an interpolating spline in two languages.
public struct ColorCurvePoint: Hashable, Sendable, Codable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws(TimelineModelError) {
        guard
            x.isFinite, y.isFinite,
            (0...1).contains(x),
            (0...1).contains(y)
        else {
            throw .invalidColor
        }
        self.x = x
        self.y = y
    }

    private enum CodingKeys: String, CodingKey {
        case x
        case y
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                x: container.decode(Double.self, forKey: .x),
                y: container.decode(Double.self, forKey: .y)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .x,
                in: container,
                debugDescription: "Invalid curve point: \(error)"
            )
        }
    }
}

/// RGB tone curves: a master curve followed by per-channel curves.
///
/// Each channel is either empty (identity) or 2...16 points with strictly
/// increasing x. Values outside the first/last point hold the endpoint value.
public struct ClipColorCurves: Hashable, Sendable, Codable {
    public let master: [ColorCurvePoint]
    public let red: [ColorCurvePoint]
    public let green: [ColorCurvePoint]
    public let blue: [ColorCurvePoint]

    public static let identity = ClipColorCurves(
        uncheckedMaster: [],
        red: [],
        green: [],
        blue: []
    )

    public init(
        master: [ColorCurvePoint] = [],
        red: [ColorCurvePoint] = [],
        green: [ColorCurvePoint] = [],
        blue: [ColorCurvePoint] = []
    ) throws(TimelineModelError) {
        try Self.validate(master)
        try Self.validate(red)
        try Self.validate(green)
        try Self.validate(blue)
        self.master = master
        self.red = red
        self.green = green
        self.blue = blue
    }

    private init(
        uncheckedMaster master: [ColorCurvePoint],
        red: [ColorCurvePoint],
        green: [ColorCurvePoint],
        blue: [ColorCurvePoint]
    ) {
        self.master = master
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var isIdentity: Bool {
        master.isEmpty && red.isEmpty && green.isEmpty && blue.isEmpty
    }

    /// Maps an input in 0...1 through master and then the requested channel
    /// (0 = red, 1 = green, 2 = blue).
    public func mapped(_ input: Double, channel: Int) -> Double {
        let clamped = min(max(input, 0), 1)
        let toned = Self.evaluate(master, clamped)
        switch channel {
        case 0:
            return Self.evaluate(red, toned)
        case 1:
            return Self.evaluate(green, toned)
        case 2:
            return Self.evaluate(blue, toned)
        default:
            return toned
        }
    }

    static func evaluate(
        _ points: [ColorCurvePoint],
        _ input: Double
    ) -> Double {
        guard let first = points.first, let last = points.last else {
            return input
        }
        if input <= first.x {
            return first.y
        }
        if input >= last.x {
            return last.y
        }
        for index in 1..<points.count {
            let upper = points[index]
            guard input <= upper.x else { continue }
            let lower = points[index - 1]
            let span = upper.x - lower.x
            guard span > 0 else { return upper.y }
            let fraction = (input - lower.x) / span
            return lower.y + (upper.y - lower.y) * fraction
        }
        return last.y
    }

    private static func validate(
        _ points: [ColorCurvePoint]
    ) throws(TimelineModelError) {
        guard points.isEmpty || (2...16).contains(points.count) else {
            throw .invalidColor
        }
        var previousX: Double?
        for point in points {
            if let previousX, point.x <= previousX {
                throw .invalidColor
            }
            previousX = point.x
        }
    }

    private enum CodingKeys: String, CodingKey {
        case master
        case red
        case green
        case blue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                master: container.decodeIfPresent([ColorCurvePoint].self, forKey: .master) ?? [],
                red: container.decodeIfPresent([ColorCurvePoint].self, forKey: .red) ?? [],
                green: container.decodeIfPresent([ColorCurvePoint].self, forKey: .green) ?? [],
                blue: container.decodeIfPresent([ColorCurvePoint].self, forKey: .blue) ?? []
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .master,
                in: container,
                debugDescription: "Invalid color curves: \(error)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !master.isEmpty {
            try container.encode(master, forKey: .master)
        }
        if !red.isEmpty {
            try container.encode(red, forKey: .red)
        }
        if !green.isEmpty {
            try container.encode(green, forKey: .green)
        }
        if !blue.isEmpty {
            try container.encode(blue, forKey: .blue)
        }
    }
}

// swiftlint:enable identifier_name inclusive_language
