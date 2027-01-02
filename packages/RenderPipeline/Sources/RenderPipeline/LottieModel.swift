// swiftlint:disable file_length identifier_name
import Foundation

/// Typed errors thrown while decoding, rasterizing or exporting Lottie content.
public enum LottieError: Error, Equatable, Sendable {
    /// The input is not valid JSON or its root is not an object.
    case invalidJSON(String)
    /// A required field is missing or has an unexpected shape.
    case invalidDocument(String)
    /// A precomposition layer references an asset that is not present.
    case missingAsset(String)
    /// Precompositions reference each other recursively.
    case cyclicPrecomposition(String)
    /// Output dimensions are not positive or exceed the supported limit.
    case invalidRenderSize
    /// A frame or time value is not finite.
    case invalidFrame
    /// An export range or export frame rate is invalid.
    case invalidExportRange
    /// The JSON file could not be read from disk.
    case cannotRead(String)
    /// The output location cannot be prepared for writing.
    case cannotWrite
    /// CoreGraphics could not create a context or draw the frame.
    case renderFailed
    /// AVAssetWriter failed to encode or append a frame.
    case writerFailed
    /// The export was cancelled.
    case cancelled
}

/// Cubic-bezier easing for one segment between two keyframes.
///
/// Lottie stores `o` (out handle) and `i` (in handle) on the keyframe that
/// starts a segment; both belong to that segment. Arrays hold one handle per
/// value dimension, with the last entry reused when a dimension is omitted.
public struct LottieEasing: Equatable, Sendable {
    public let outX: [Double]
    public let outY: [Double]
    public let inX: [Double]
    public let inY: [Double]

    public init(outX: [Double], outY: [Double], inX: [Double], inY: [Double]) {
        self.outX = outX
        self.outY = outY
        self.inX = inX
        self.inY = inY
    }

    /// Handles that produce a straight line: `o = (0, 0)`, `i = (1, 1)`.
    public static let linear = LottieEasing(outX: [0], outY: [0], inX: [1], inY: [1])
}

/// One keyframe of an animated property.
public struct LottieKeyframe: Equatable, Sendable {
    /// Composition or layer-local frame, depending on the owning property.
    public let frame: Double
    /// Value at `frame`.
    public let value: [Double]
    /// Legacy bodymovin end value of the segment starting at this keyframe.
    public let endValue: [Double]?
    /// Hold keyframes keep `value` until the next keyframe.
    public let hold: Bool
    /// Easing for the segment from this keyframe to the next one.
    public let easing: LottieEasing?

    public init(
        frame: Double,
        value: [Double],
        endValue: [Double]? = nil,
        hold: Bool = false,
        easing: LottieEasing? = nil
    ) {
        self.frame = frame
        self.value = value
        self.endValue = endValue
        self.hold = hold
        self.easing = easing
    }
}

/// A static or keyframed Lottie value. Components are kept as `Double`s so
/// scalars, 2D vectors and colors share one evaluator.
public struct LottieProperty: Equatable, Sendable {
    public let keyframes: [LottieKeyframe]

    public init(keyframes: [LottieKeyframe]) {
        self.keyframes = keyframes
    }

    public init(constant value: [Double]) {
        self.keyframes = [LottieKeyframe(frame: 0, value: value)]
    }

    /// True when the property changes over time.
    public var isAnimated: Bool {
        keyframes.count > 1
    }

    /// The value when the property has at most one keyframe.
    public var staticValue: [Double]? {
        keyframes.count == 1 ? keyframes[0].value : nil
    }

    /// Evaluates the property at `frame`, holding the first/last value outside
    /// the keyframe range and applying per-component cubic-bezier easing.
    public func value(atFrame frame: Double) -> [Double] {
        guard let first = keyframes.first else { return [] }
        if keyframes.count == 1 || frame <= first.frame { return first.value }
        guard let last = keyframes.last else { return [] }
        if frame >= last.frame { return last.endValue ?? last.value }
        var index = 0
        while index + 1 < keyframes.count, keyframes[index + 1].frame <= frame {
            index += 1
        }
        let current = keyframes[index]
        let next = keyframes[index + 1]
        let span = next.frame - current.frame
        if current.hold || span <= 0 { return current.value }
        let target = current.endValue ?? next.value
        let progress = min(max((frame - current.frame) / span, 0), 1)
        let count = max(current.value.count, target.count)
        var result = [Double](repeating: 0, count: count)
        for component in 0..<count {
            let from = Self.component(current.value, component)
            let to = Self.component(target, component)
            let eased = Self.easedProgress(progress, component: component, easing: current.easing)
            result[component] = from + (to - from) * eased
        }
        return result
    }

    /// Builds a 2D property from independent `x`/`y` properties, as produced by
    /// Lottie's "separate dimensions" position form. Keyframe times are merged;
    /// a component whose keyframes do not line up falls back to linear within
    /// the sub-segment, while values at every keyframe remain exact.
    static func combined(x: LottieProperty, y: LottieProperty) -> LottieProperty {
        if !x.isAnimated && !y.isAnimated {
            return LottieProperty(constant: [x.value(atFrame: 0).first ?? 0, y.value(atFrame: 0).first ?? 0])
        }
        var times: Set<Double> = []
        for keyframe in x.keyframes { times.insert(keyframe.frame) }
        for keyframe in y.keyframes { times.insert(keyframe.frame) }
        let sorted = times.sorted()
        var keyframes: [LottieKeyframe] = []
        for (index, time) in sorted.enumerated() {
            let xValue = x.value(atFrame: time).first ?? 0
            let yValue = y.value(atFrame: time).first ?? 0
            var easing: LottieEasing?
            if index + 1 < sorted.count {
                let nextTime = sorted[index + 1]
                let xEasing = x.segmentEasing(startingAt: time, endingAt: nextTime)
                let yEasing = y.segmentEasing(startingAt: time, endingAt: nextTime)
                easing = LottieEasing(
                    outX: [xEasing?.outX.first ?? 0, yEasing?.outX.first ?? 0],
                    outY: [xEasing?.outY.first ?? 0, yEasing?.outY.first ?? 0],
                    inX: [xEasing?.inX.first ?? 1, yEasing?.inX.first ?? 1],
                    inY: [xEasing?.inY.first ?? 1, yEasing?.inY.first ?? 1]
                )
            }
            let hold = x.isHold(atFrame: time) || y.isHold(atFrame: time)
            keyframes.append(LottieKeyframe(frame: time, value: [xValue, yValue], hold: hold, easing: easing))
        }
        return LottieProperty(keyframes: keyframes)
    }

    private func segmentEasing(startingAt start: Double, endingAt end: Double) -> LottieEasing? {
        guard let index = keyframes.firstIndex(where: { $0.frame == start }) else { return nil }
        guard index + 1 < keyframes.count, keyframes[index + 1].frame == end else { return nil }
        return keyframes[index].easing
    }

    private func isHold(atFrame frame: Double) -> Bool {
        keyframes.first(where: { $0.frame == frame })?.hold ?? false
    }

    private static func component(_ values: [Double], _ index: Int) -> Double {
        if index < values.count { return values[index] }
        return values.last ?? 0
    }

    private static func easedProgress(_ progress: Double, component dimension: Int, easing: LottieEasing?) -> Double {
        guard let easing else { return progress }
        let x1 = min(max(component(easing.outX, dimension), 0), 1)
        let y1 = component(easing.outY, dimension)
        let x2 = min(max(component(easing.inX, dimension), 0), 1)
        let y2 = component(easing.inY, dimension)
        // A curve whose control points sit on the diagonal is the identity, and
        // the (0,0)-(1,1) pair is by far the most common easing in exports.
        if x1 == y1 && x2 == y2 { return progress }
        if x1 == 0 && y1 == 0 && x2 == 1 && y2 == 1 { return progress }
        // Bisection is a little slower than Newton's method but cannot diverge
        // for flat handles; 32 iterations settle well below 8-bit pixel error.
        var lower = 0.0
        var upper = 1.0
        var estimate = progress
        for _ in 0..<32 {
            let x = cubic(estimate, x1, x2)
            if abs(x - progress) < 1e-9 { break }
            if x < progress { lower = estimate } else { upper = estimate }
            estimate = (lower + upper) / 2
        }
        return cubic(estimate, y1, y2)
    }

    private static func cubic(_ u: Double, _ p1: Double, _ p2: Double) -> Double {
        let inverse = 1 - u
        return 3 * inverse * inverse * u * p1 + 3 * inverse * u * u * p2 + u * u * u
    }
}

/// Transform shared by layers and shape groups. Values are raw Lottie units:
/// positions/anchors in pixels, scale in percent (`100` = 1x), rotation in
/// degrees (positive clockwise in Lottie's y-down space), opacity in percent.
public struct LottieTransform: Equatable, Sendable {
    public let anchor: LottieProperty
    public let position: LottieProperty
    public let scale: LottieProperty
    public let rotation: LottieProperty
    public let opacity: LottieProperty

    public init(
        anchor: LottieProperty = LottieProperty(constant: [0, 0]),
        position: LottieProperty = LottieProperty(constant: [0, 0]),
        scale: LottieProperty = LottieProperty(constant: [100, 100]),
        rotation: LottieProperty = LottieProperty(constant: [0]),
        opacity: LottieProperty = LottieProperty(constant: [100])
    ) {
        self.anchor = anchor
        self.position = position
        self.scale = scale
        self.rotation = rotation
        self.opacity = opacity
    }

    public static let identity = LottieTransform()
}

/// Straight (non-premultiplied) sRGB-like color in Lottie's 0...1 range.
public struct LottieColor: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Parses `#RRGGBB` or `#RRGGBBAA` (the leading `#` is optional), as used
    /// by solid layers.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6 || digits.count == 8, let value = UInt32(digits, radix: 16) else {
            return nil
        }
        if digits.count == 6 {
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
            alpha = 1
        } else {
            red = Double((value >> 24) & 0xFF) / 255
            green = Double((value >> 16) & 0xFF) / 255
            blue = Double((value >> 8) & 0xFF) / 255
            alpha = Double(value & 0xFF) / 255
        }
    }
}

/// The subset of bodymovin layer types the importer understands.
public enum LottieLayerKind: Equatable, Sendable {
    case shape
    case precomposition
    case solid
    case null
    /// Any other layer type (image, text, camera, audio, ...); kept for model
    /// fidelity and skipped during rendering.
    case other(Int)
}

/// One entry of a composition's `layers` array.
public struct LottieLayer: Equatable, Sendable {
    public let name: String?
    public let kind: LottieLayerKind
    /// Asset id for precomposition layers.
    public let refId: String?
    /// Layer start time (`st`) in composition frames.
    public let startTime: Double
    /// First composition frame on which the layer is visible.
    public let inPoint: Double
    /// First composition frame after the layer is no longer visible.
    public let outPoint: Double
    public let hidden: Bool
    public let transform: LottieTransform
    /// Root shape items for `.shape` layers; a root-level `tr` is wrapped in a
    /// synthetic group so the renderer only deals with group transforms.
    public let shapes: [LottieShapeItem]
    public let solidColor: LottieColor?
    public let solidWidth: Double?
    public let solidHeight: Double?
    public let precompWidth: Double?
    public let precompHeight: Double?

    public init(
        name: String? = nil,
        kind: LottieLayerKind,
        refId: String? = nil,
        startTime: Double = 0,
        inPoint: Double = 0,
        outPoint: Double,
        hidden: Bool = false,
        transform: LottieTransform = .identity,
        shapes: [LottieShapeItem] = [],
        solidColor: LottieColor? = nil,
        solidWidth: Double? = nil,
        solidHeight: Double? = nil,
        precompWidth: Double? = nil,
        precompHeight: Double? = nil
    ) {
        self.name = name
        self.kind = kind
        self.refId = refId
        self.startTime = startTime
        self.inPoint = inPoint
        self.outPoint = outPoint
        self.hidden = hidden
        self.transform = transform
        self.shapes = shapes
        self.solidColor = solidColor
        self.solidWidth = solidWidth
        self.solidHeight = solidHeight
        self.precompWidth = precompWidth
        self.precompHeight = precompHeight
    }
}

/// A precomposition or image entry of the document's `assets` array. Image
/// assets are kept with `isPrecomposition == false` and no layers; image
/// layers themselves are unsupported and skipped.
public struct LottieAsset: Equatable, Sendable {
    public let id: String
    public let name: String?
    public let isPrecomposition: Bool
    public let width: Double?
    public let height: Double?
    public let frameRate: Double?
    public let layers: [LottieLayer]

    public init(
        id: String,
        name: String? = nil,
        isPrecomposition: Bool = true,
        width: Double? = nil,
        height: Double? = nil,
        frameRate: Double? = nil,
        layers: [LottieLayer] = []
    ) {
        self.id = id
        self.name = name
        self.isPrecomposition = isPrecomposition
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.layers = layers
    }
}

/// A decoded Lottie (bodymovin) animation.
///
/// Time is expressed in composition frames at `frameRate`, matching Lottie
/// itself; `[inPoint, outPoint)` is the composition's active frame range and
/// each layer is visible on `[layer.inPoint, layer.outPoint)`.
public struct LottieDocument: Equatable, Sendable {
    public let name: String?
    public let width: Int
    public let height: Int
    public let frameRate: Double
    public let inPoint: Double
    public let outPoint: Double
    public let layers: [LottieLayer]
    public let assets: [LottieAsset]

    public init(
        name: String? = nil,
        width: Int,
        height: Int,
        frameRate: Double,
        inPoint: Double = 0,
        outPoint: Double,
        layers: [LottieLayer],
        assets: [LottieAsset] = []
    ) {
        self.name = name
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.inPoint = inPoint
        self.outPoint = outPoint
        self.layers = layers
        self.assets = assets
    }

    /// Decodes a Lottie JSON document, throwing a typed error for malformed
    /// input or references to missing precomposition assets.
    public init(data: Data) throws(LottieError) {
        self = try LottieParser.parse(data: data)
    }

    /// Decodes a Lottie JSON document from a UTF-8 string.
    public init(json: String) throws(LottieError) {
        self = try LottieParser.parse(json: json)
    }

    /// Decodes a Lottie JSON file on disk.
    public init(contentsOf url: URL) throws(LottieError) {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw .cannotRead(url.path)
        }
        try self.init(data: data)
    }

    /// Length of the composition in frames (`outPoint - inPoint`).
    public var durationFrames: Double {
        outPoint - inPoint
    }

    /// Length of the composition in seconds.
    public var duration: Double {
        frameRate > 0 ? durationFrames / frameRate : 0
    }

    /// Whole frames covered by `[inPoint, outPoint)`.
    public var frameCount: Int {
        max(0, Int(durationFrames.rounded()))
    }

    /// Looks up an asset (precomposition or image) by its bodymovin `id`.
    public func asset(id: String) -> LottieAsset? {
        assets.first { $0.id == id }
    }
}
// swiftlint:enable file_length identifier_name
