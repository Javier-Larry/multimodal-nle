// Mask vertices use the conventional x/y pair; longer names hurt clarity.
// swiftlint:disable identifier_name

/// One normalized vertex of a clip mask.
public struct MaskPoint: Hashable, Sendable, Codable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) throws(TimelineModelError) {
        guard
            x.isFinite, y.isFinite,
            (0...1).contains(x),
            (0...1).contains(y)
        else {
            throw .invalidMask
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
                debugDescription: "Invalid mask point: \(error)"
            )
        }
    }
}

/// A closed, straight-line polygon in normalized clip coordinates.
///
/// Polygon masks cover the common interview/product inserts and are enough for
/// M6. Bezier handles and animated paths can be added later without changing
/// the shape of this object; the renderer already multiplies a coverage map.
public struct ClipMask: Hashable, Sendable, Codable {
    public let id: MaskID
    public let points: [MaskPoint]
    public let feather: Double
    public let isInverted: Bool

    public init(
        id: MaskID = MaskID(),
        points: [MaskPoint],
        feather: Double = 0,
        isInverted: Bool = false
    ) throws(TimelineModelError) {
        guard
            (3...256).contains(points.count),
            feather.isFinite,
            (0...0.5).contains(feather)
        else {
            throw .invalidMask
        }
        self.id = id
        self.points = points
        self.feather = feather
        self.isInverted = isInverted
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case points
        case feather
        case isInverted
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: container.decode(MaskID.self, forKey: .id),
                points: container.decode([MaskPoint].self, forKey: .points),
                feather: container.decodeIfPresent(
                    Double.self,
                    forKey: .feather
                ) ?? 0,
                isInverted: container.decodeIfPresent(
                    Bool.self,
                    forKey: .isInverted
                ) ?? false
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .points,
                in: container,
                debugDescription: "Invalid mask: \(error)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(points, forKey: .points)
        if feather != 0 {
            try container.encode(feather, forKey: .feather)
        }
        if isInverted {
            try container.encode(isInverted, forKey: .isInverted)
        }
    }
}

// swiftlint:enable identifier_name
