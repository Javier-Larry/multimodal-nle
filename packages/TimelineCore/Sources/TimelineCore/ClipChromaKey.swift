/// An RGB color in the same normalized space as the render pipeline.
///
/// Keeping this tiny type instead of `CGColor` keeps L1 free of CoreGraphics
/// and makes the value round-trip through JSON without a color-space debate.
public struct ClipColorRGB: Hashable, Sendable, Codable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public static let green = ClipColorRGB(
        uncheckedRed: 0,
        green: 1,
        blue: 0
    )
    public static let blue = ClipColorRGB(
        uncheckedRed: 0,
        green: 0,
        blue: 1
    )
    public static let white = ClipColorRGB(
        uncheckedRed: 1,
        green: 1,
        blue: 1
    )
    public static let black = ClipColorRGB(
        uncheckedRed: 0,
        green: 0,
        blue: 0
    )

    public init(
        red: Double,
        green: Double,
        blue: Double
    ) throws(TimelineModelError) {
        guard
            red.isFinite, green.isFinite, blue.isFinite,
            (0...1).contains(red),
            (0...1).contains(green),
            (0...1).contains(blue)
        else {
            throw .invalidChromaKey
        }
        self.init(uncheckedRed: red, green: green, blue: blue)
    }

    init(uncheckedRed red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    private enum CodingKeys: String, CodingKey {
        case red
        case green
        case blue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                red: container.decode(Double.self, forKey: .red),
                green: container.decode(Double.self, forKey: .green),
                blue: container.decode(Double.self, forKey: .blue)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .red,
                in: container,
                debugDescription: "Invalid color: \(error)"
            )
        }
    }
}

/// Chroma key settings for one clip.
///
/// The shader converts the key color and each pixel's chroma to the Cb/Cr
/// plane, so brightness changes in the source do not move the key. `tolerance`
/// is the distance that is still fully transparent and `softness` widens the
/// transition into the foreground. `spill` suppresses the key color reflected
/// on edges.
public struct ClipChromaKey: Hashable, Sendable, Codable {
    public let keyColor: ClipColorRGB
    public let tolerance: Double
    public let softness: Double
    public let spill: Double

    public init(
        keyColor: ClipColorRGB = .green,
        tolerance: Double = 0.2,
        softness: Double = 0.1,
        spill: Double = 0.5
    ) throws(TimelineModelError) {
        guard
            tolerance.isFinite, (0...1).contains(tolerance),
            softness.isFinite, (0...1).contains(softness),
            spill.isFinite, (0...1).contains(spill)
        else {
            throw .invalidChromaKey
        }
        self.keyColor = keyColor
        self.tolerance = tolerance
        self.softness = softness
        self.spill = spill
    }

    private enum CodingKeys: String, CodingKey {
        case keyColor
        case tolerance
        case softness
        case spill
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                keyColor: container.decodeIfPresent(
                    ClipColorRGB.self,
                    forKey: .keyColor
                ) ?? .green,
                tolerance: container.decodeIfPresent(
                    Double.self,
                    forKey: .tolerance
                ) ?? 0.2,
                softness: container.decodeIfPresent(
                    Double.self,
                    forKey: .softness
                ) ?? 0.1,
                spill: container.decodeIfPresent(
                    Double.self,
                    forKey: .spill
                ) ?? 0.5
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .keyColor,
                in: container,
                debugDescription: "Invalid chroma key: \(error)"
            )
        }
    }

    /// Defaults are omitted; a green key with stock thresholds stays compact.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keyColor, forKey: .keyColor)
        if tolerance != 0.2 {
            try container.encode(tolerance, forKey: .tolerance)
        }
        if softness != 0.1 {
            try container.encode(softness, forKey: .softness)
        }
        if spill != 0.5 {
            try container.encode(spill, forKey: .spill)
        }
    }
}
