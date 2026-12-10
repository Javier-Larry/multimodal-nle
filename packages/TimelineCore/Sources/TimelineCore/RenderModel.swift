import Foundation

/// Per-clip picture transform. Positions are fractions of the render frame:
/// `positionX == 1` moves the clip one full frame width, `positionY` is positive
/// downward to match screen coordinates. Rotation is clockwise in degrees.
public struct ClipTransform: Hashable, Sendable, Codable {
    public var positionX: Double
    public var positionY: Double
    public var scale: Double
    public var rotationDegrees: Double
    public var opacity: Double

    public static let identity = ClipTransform()

    public init(
        positionX: Double = 0,
        positionY: Double = 0,
        scale: Double = 1,
        rotationDegrees: Double = 0,
        opacity: Double = 1
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.opacity = opacity
    }

    public var isIdentity: Bool { self == .identity }

    var isValid: Bool {
        positionX.isFinite
            && positionY.isFinite
            && scale.isFinite
            && scale > 0
            && rotationDegrees.isFinite
            && opacity.isFinite
            && (0...1).contains(opacity)
    }

    private enum CodingKeys: String, CodingKey {
        case positionX
        case positionY
        case scale
        case rotationDegrees
        case opacity
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            positionX: try container.decodeIfPresent(Double.self, forKey: .positionX) ?? 0,
            positionY: try container.decodeIfPresent(Double.self, forKey: .positionY) ?? 0,
            scale: try container.decodeIfPresent(Double.self, forKey: .scale) ?? 1,
            rotationDegrees: try container.decodeIfPresent(
                Double.self,
                forKey: .rotationDegrees
            ) ?? 0,
            opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        )
    }

    /// Defaults are omitted so a still, opaque clip stays compact.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if positionX != 0 {
            try container.encode(positionX, forKey: .positionX)
        }
        if positionY != 0 {
            try container.encode(positionY, forKey: .positionY)
        }
        if scale != 1 {
            try container.encode(scale, forKey: .scale)
        }
        if rotationDegrees != 0 {
            try container.encode(rotationDegrees, forKey: .rotationDegrees)
        }
        if opacity != 1 {
            try container.encode(opacity, forKey: .opacity)
        }
    }
}

public enum ClipBlendMode: String, CaseIterable, Hashable, Sendable, Codable {
    case normal
    case add
    case multiply
    case screen
}

public enum TransitionKind: String, CaseIterable, Hashable, Sendable, Codable {
    case crossDissolve
    case wipe
    case slide
}

/// A transition at the cut after a clip. Rendering may shorten it to the
/// outgoing asset's available handle; the model only validates positive
/// duration and that the next clip is adjacent.
public struct Transition: Hashable, Sendable, Codable {
    public let kind: TransitionKind
    public let duration: RationalTime

    public init(
        kind: TransitionKind,
        duration: RationalTime
    ) throws(TimelineModelError) {
        guard duration > .zero else {
            throw .invalidTransition
        }
        self.kind = kind
        self.duration = duration
    }
}
