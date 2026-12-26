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

/// One keyframe of an animated mask polygon. Points correspond by index to
/// the mask's base polygon, so every keyframe has the same vertex count.
public struct MaskKeyframe: Hashable, Sendable, Codable {
    /// Clip-local destination time.
    public let time: RationalTime
    public let points: [MaskPoint]
    public let easing: KeyframeEasing

    public init(
        time: RationalTime,
        points: [MaskPoint],
        easing: KeyframeEasing = .linear
    ) throws(TimelineModelError) {
        guard time >= .zero, (3...256).contains(points.count) else {
            throw .invalidMask
        }
        self.time = time
        self.points = points
        self.easing = easing
    }

    private enum CodingKeys: String, CodingKey {
        case time
        case points
        case easing
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                time: container.decode(RationalTime.self, forKey: .time),
                points: container.decode([MaskPoint].self, forKey: .points),
                easing: container.decodeIfPresent(
                    KeyframeEasing.self,
                    forKey: .easing
                ) ?? .linear
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .time,
                in: container,
                debugDescription: "Invalid mask keyframe: \(error)"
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
    /// 0 keeps the polygon sharp; 1 subdivides it three times, rounding corners
    /// like a smooth bezier path. Stored as a small scalar so the renderer can
    /// flatten it deterministically.
    public let smoothing: Double
    public let keyframes: [MaskKeyframe]

    public init(
        id: MaskID = MaskID(),
        points: [MaskPoint],
        feather: Double = 0,
        isInverted: Bool = false,
        smoothing: Double = 0,
        keyframes: [MaskKeyframe] = []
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
        var previousTime: RationalTime?
        for keyframe in keyframes {
            guard keyframe.points.count == points.count else {
                throw .invalidMask
            }
            if let previousTime, keyframe.time <= previousTime {
                throw .invalidMask
            }
            previousTime = keyframe.time
        }
        self.id = id
        self.points = points
        self.feather = feather
        self.isInverted = isInverted
        self.smoothing = smoothing
        self.keyframes = keyframes
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case points
        case feather
        case isInverted
        case smoothing
        case keyframes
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
                ) ?? 0,
                keyframes: container.decodeIfPresent(
                    [MaskKeyframe].self,
                    forKey: .keyframes
                ) ?? []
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
        if !keyframes.isEmpty {
            try container.encode(keyframes, forKey: .keyframes)
        }
    }

    public var isAnimated: Bool { !keyframes.isEmpty }

    /// Evaluates the polygon at a clip-local destination time.
    public func points(at time: RationalTime, duration: RationalTime) -> [MaskPoint] {
        guard let first = keyframes.first, let last = keyframes.last else {
            return points
        }
        if time <= first.time {
            return first.points
        }
        if time >= last.time {
            return last.points
        }
        for index in 1..<keyframes.count {
            let upper = keyframes[index]
            guard time <= upper.time else { continue }
            let lower = keyframes[index - 1]
            guard let span = try? upper.time - lower.time,
                  span > .zero,
                  let delta = try? time - lower.time
            else {
                return upper.points
            }
            let fraction = delta.doubleSeconds / span.doubleSeconds
            return Self.interpolate(
                from: lower.points,
                to: upper.points,
                fraction: lower.easing.progress(fraction)
            )
        }
        return last.points
    }

    static func interpolate(
        from start: [MaskPoint],
        to end: [MaskPoint],
        fraction: Double
    ) -> [MaskPoint] {
        let oneMinus = 1 - fraction
        return zip(start, end).map { lhs, rhs in
            let x = lhs.x * oneMinus + rhs.x * fraction
            let y = lhs.y * oneMinus + rhs.y * fraction
            let inHandle = interpolateHandle(lhs.inHandle, rhs.inHandle, fraction)
            let outHandle = interpolateHandle(lhs.outHandle, rhs.outHandle, fraction)
            return (try? MaskPoint(x: x, y: y, inHandle: inHandle, outHandle: outHandle))
                ?? lhs
        }
    }

    private static func interpolateHandle(
        _ start: MaskHandle?,
        _ end: MaskHandle?,
        _ fraction: Double
    ) -> MaskHandle? {
        guard let start, let end else { return nil }
        let oneMinus = 1 - fraction
        return try? MaskHandle(
            dx: start.dx * oneMinus + end.dx * fraction,
            dy: start.dy * oneMinus + end.dy * fraction
        )
    }

    public func windowed(
        _ range: TimeRange,
        oldDuration: RationalTime
    ) throws -> ClipMask {
        guard !keyframes.isEmpty else {
            return self
        }
        let startPoints = points(at: range.start, duration: oldDuration)
        let endPoints = points(at: range.end, duration: oldDuration)
        var windowed: [MaskKeyframe] = [
            try MaskKeyframe(time: .zero, points: startPoints)
        ]
        for keyframe in keyframes where range.start < keyframe.time && keyframe.time < range.end {
            guard let offset = try? keyframe.time - range.start else { continue }
            if offset == .zero || offset == range.duration {
                continue
            }
            windowed.append(
                try MaskKeyframe(
                    time: offset,
                    points: keyframe.points,
                    easing: keyframe.easing
                )
            )
        }
        windowed.append(
            try MaskKeyframe(time: range.duration, points: endPoints)
        )
        // Two keyframes can land on the same quantized time; keep the later
        // posture at the clip end.
        var deduped: [MaskKeyframe] = []
        for keyframe in windowed {
            if let last = deduped.last, keyframe.time <= last.time {
                if let replacement = try? MaskKeyframe(
                    time: last.time,
                    points: keyframe.points,
                    easing: last.easing
                ) {
                    deduped[deduped.count - 1] = replacement
                }
            } else {
                deduped.append(keyframe)
            }
        }
        return try ClipMask(
            id: id,
            points: points,
            feather: feather,
            isInverted: isInverted,
            smoothing: smoothing,
            keyframes: deduped
        )
    }

    func mappingTimes(
        _ transform: (RationalTime) throws -> RationalTime
    ) throws -> ClipMask {
        guard !keyframes.isEmpty else { return self }
        let mapped = try keyframes.map { keyframe in
            try MaskKeyframe(
                time: transform(keyframe.time),
                points: keyframe.points,
                easing: keyframe.easing
            )
        }
        return try ClipMask(
            id: id,
            points: points,
            feather: feather,
            isInverted: isInverted,
            smoothing: smoothing,
            keyframes: mapped
        )
    }
}

// swiftlint:enable identifier_name
