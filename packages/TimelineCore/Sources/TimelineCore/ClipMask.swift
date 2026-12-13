// Mask vertices use the conventional x/y pair; longer names hurt clarity.
// swiftlint:disable identifier_name

/// A cubic control handle relative to its mask vertex. Values are normalized
/// offsets, so a handle at (0.1, 0) sits 10% of the frame to the right.
public struct MaskHandle: Hashable, Sendable, Codable {
    public let dx: Double
    public let dy: Double

    public init(dx: Double, dy: Double) throws(TimelineModelError) {
        guard
            dx.isFinite, dy.isFinite,
            (-0.5...0.5).contains(dx),
            (-0.5...0.5).contains(dy)
        else {
            throw .invalidMask
        }
        self.dx = dx
        self.dy = dy
    }
}

/// One normalized vertex of a clip mask, with optional cubic handles.
public struct MaskPoint: Hashable, Sendable, Codable {
    public let x: Double
    public let y: Double
    public let inHandle: MaskHandle?
    public let outHandle: MaskHandle?

    public init(
        x: Double,
        y: Double,
        inHandle: MaskHandle? = nil,
        outHandle: MaskHandle? = nil
    ) throws(TimelineModelError) {
        guard
            x.isFinite, y.isFinite,
            (0...1).contains(x),
            (0...1).contains(y)
        else {
            throw .invalidMask
        }
        self.x = x
        self.y = y
        self.inHandle = inHandle
        self.outHandle = outHandle
    }

    private enum CodingKeys: String, CodingKey {
        case x
        case y
        case inHandle
        case outHandle
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                x: container.decode(Double.self, forKey: .x),
                y: container.decode(Double.self, forKey: .y),
                inHandle: container.decodeIfPresent(
                    MaskHandle.self,
                    forKey: .inHandle
                ),
                outHandle: container.decodeIfPresent(
                    MaskHandle.self,
                    forKey: .outHandle
                )
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .x,
                in: container,
                debugDescription: "Invalid mask point: \(error)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(x, forKey: .x)
        try container.encode(y, forKey: .y)
        try container.encodeIfPresent(inHandle, forKey: .inHandle)
        try container.encodeIfPresent(outHandle, forKey: .outHandle)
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
    /// 0 keeps the polygon sharp; 1 subdivides it three times, rounding corners
    /// like a smooth bezier path. Stored as a small scalar so the renderer can
    /// flatten it deterministically.
    public let smoothing: Double

    public init(
        id: MaskID = MaskID(),
        points: [MaskPoint],
        feather: Double = 0,
        isInverted: Bool = false,
        smoothing: Double = 0
    ) throws(TimelineModelError) {
        guard
            (3...256).contains(points.count),
            feather.isFinite,
            (0...0.5).contains(feather),
            smoothing.isFinite,
            (0...1).contains(smoothing)
        else {
            throw .invalidMask
        }
        self.id = id
        self.points = points
        self.feather = feather
        self.isInverted = isInverted
        self.smoothing = smoothing
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case points
        case feather
        case isInverted
        case smoothing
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
                ) ?? false,
                smoothing: container.decodeIfPresent(
                    Double.self,
                    forKey: .smoothing
                ) ?? 0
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
        if smoothing != 0 {
            try container.encode(smoothing, forKey: .smoothing)
        }
    }
}

// swiftlint:enable identifier_name
