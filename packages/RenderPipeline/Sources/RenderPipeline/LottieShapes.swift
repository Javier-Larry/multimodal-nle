// swiftlint:disable identifier_name
import Foundation

/// Rectangle shape (`rc`). `position` is the center and `size` the width and
/// height; `roundness` is the corner radius in pixels.
public struct LottieRectangle: Equatable, Sendable {
    public let name: String?
    public let position: LottieProperty
    public let size: LottieProperty
    public let roundness: LottieProperty
    /// `d == 3` reverses the contour direction.
    public let reversed: Bool

    public init(
        name: String? = nil,
        position: LottieProperty = LottieProperty(constant: [0, 0]),
        size: LottieProperty = LottieProperty(constant: [0, 0]),
        roundness: LottieProperty = LottieProperty(constant: [0]),
        reversed: Bool = false
    ) {
        self.name = name
        self.position = position
        self.size = size
        self.roundness = roundness
        self.reversed = reversed
    }
}

/// Ellipse shape (`el`). `position` is the center and `size` the full width
/// and height of the ellipse.
public struct LottieEllipse: Equatable, Sendable {
    public let name: String?
    public let position: LottieProperty
    public let size: LottieProperty
    public let reversed: Bool

    public init(
        name: String? = nil,
        position: LottieProperty = LottieProperty(constant: [0, 0]),
        size: LottieProperty = LottieProperty(constant: [0, 0]),
        reversed: Bool = false
    ) {
        self.name = name
        self.position = position
        self.size = size
        self.reversed = reversed
    }
}

/// A 2D point in Lottie's y-down coordinate space.
public struct LottiePoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// A bodymovin bezier path (`sh`). Tangents are relative to their vertex.
public struct LottieBezierPath: Equatable, Sendable {
    public let vertices: [LottiePoint]
    public let inTangents: [LottiePoint]
    public let outTangents: [LottiePoint]
    public let closed: Bool

    public init(
        vertices: [LottiePoint] = [],
        inTangents: [LottiePoint] = [],
        outTangents: [LottiePoint] = [],
        closed: Bool = false
    ) {
        self.vertices = vertices
        self.inTangents = inTangents
        self.outTangents = outTangents
        self.closed = closed
    }
}

/// Custom path shape (`sh`). Path values are captured statically; animated
/// path data keeps the first keyframe instead of dropping the shape.
public struct LottiePathShape: Equatable, Sendable {
    public let name: String?
    public let path: LottieBezierPath
    public let reversed: Bool

    public init(name: String? = nil, path: LottieBezierPath, reversed: Bool = false) {
        self.name = name
        self.path = path
        self.reversed = reversed
    }
}

/// Stroke line cap; raw values match bodymovin's `lc`.
public enum LottieLineCap: Int, Equatable, Sendable {
    case butt = 1
    case round = 2
    case square = 3
}

/// Stroke line join; raw values match bodymovin's `lj`.
public enum LottieLineJoin: Int, Equatable, Sendable {
    case miter = 1
    case round = 2
    case bevel = 3
}

/// Solid fill style (`fl`). `color` is `[r, g, b]` or `[r, g, b, a]` in 0...1
/// and `opacity` is a percentage.
public struct LottieFill: Equatable, Sendable {
    public let name: String?
    public let color: LottieProperty
    public let opacity: LottieProperty
    /// `r == 2` selects the even-odd fill rule.
    public let evenOdd: Bool

    public init(
        name: String? = nil,
        color: LottieProperty = LottieProperty(constant: [0, 0, 0, 1]),
        opacity: LottieProperty = LottieProperty(constant: [100]),
        evenOdd: Bool = false
    ) {
        self.name = name
        self.color = color
        self.opacity = opacity
        self.evenOdd = evenOdd
    }
}

/// Solid stroke style (`st`). Dashes (`d`) are not part of the supported
/// subset and are ignored by the parser.
public struct LottieStroke: Equatable, Sendable {
    public let name: String?
    public let color: LottieProperty
    public let opacity: LottieProperty
    public let width: LottieProperty
    public let lineCap: LottieLineCap
    public let lineJoin: LottieLineJoin
    public let miterLimit: Double

    public init(
        name: String? = nil,
        color: LottieProperty = LottieProperty(constant: [0, 0, 0, 1]),
        opacity: LottieProperty = LottieProperty(constant: [100]),
        width: LottieProperty = LottieProperty(constant: [1]),
        lineCap: LottieLineCap = .butt,
        lineJoin: LottieLineJoin = .miter,
        miterLimit: Double = 4
    ) {
        self.name = name
        self.color = color
        self.opacity = opacity
        self.width = width
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.miterLimit = miterLimit
    }
}

/// How a trim path treats multiple contours in the same group.
public enum LottieTrimMode: Equatable, Sendable {
    /// `m == 1`: each contour gets the same trim range over its own length.
    case parallel
    /// `m == 2`: contours are concatenated into one continuous sequence.
    case sequential
}

/// Trim path modifier (`tm`). `start`/`end` are percentages of the path
/// length and `offset` is a rotation in degrees (`360` = one full turn).
public struct LottieTrimPath: Equatable, Sendable {
    public let name: String?
    public let start: LottieProperty
    public let end: LottieProperty
    public let offset: LottieProperty
    public let mode: LottieTrimMode

    public init(
        name: String? = nil,
        start: LottieProperty = LottieProperty(constant: [0]),
        end: LottieProperty = LottieProperty(constant: [100]),
        offset: LottieProperty = LottieProperty(constant: [0]),
        mode: LottieTrimMode = .parallel
    ) {
        self.name = name
        self.start = start
        self.end = end
        self.offset = offset
        self.mode = mode
    }
}

/// A shape group (`gr`): child items plus the group's `tr` transform.
public struct LottieShapeGroup: Equatable, Sendable {
    public let name: String?
    public let items: [LottieShapeItem]
    public let transform: LottieTransform

    public init(name: String? = nil, items: [LottieShapeItem], transform: LottieTransform = .identity) {
        self.name = name
        self.items = items
        self.transform = transform
    }
}

/// One entry of a shape group's `it` array (or of a shape layer's `shapes`).
/// Group transforms are carried by `LottieShapeGroup`, never as an item.
public enum LottieShapeItem: Equatable, Sendable {
    case group(LottieShapeGroup)
    case rectangle(LottieRectangle)
    case ellipse(LottieEllipse)
    case path(LottiePathShape)
    case fill(LottieFill)
    case stroke(LottieStroke)
    case trim(LottieTrimPath)
}
// swiftlint:enable identifier_name
