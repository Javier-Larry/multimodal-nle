// swiftlint:disable cyclomatic_complexity file_length function_body_length identifier_name type_body_length
import CoreFoundation
import Foundation

/// Decodes bodymovin/Lottie JSON into the public `LottieDocument` model.
public enum LottieParser {
    /// Decodes a Lottie JSON document from raw bytes.
    public static func parse(data: Data) throws(LottieError) -> LottieDocument {
        let rootValue: Any
        do {
            rootValue = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw .invalidJSON("not valid JSON: \(error.localizedDescription)")
        }
        guard rootValue is [String: Any] else {
            throw .invalidJSON("top-level JSON value must be an object")
        }
        let root = try LottieJSONObject(rootValue, "root")
        let width = try integer(root, key: "w", context: "root")
        let height = try integer(root, key: "h", context: "root")
        guard (1...8192).contains(width), (1...8192).contains(height) else {
            throw .invalidDocument("root.w/h: dimensions must be integers between 1 and 8192")
        }
        let frameRate = try root.requiredNumber("fr", "root")
        guard frameRate.isFinite, frameRate > 0, frameRate <= 240 else {
            throw .invalidDocument("root.fr: expected a frame rate greater than 0 and at most 240")
        }
        let inPoint = try root.requiredNumber("ip", "root")
        let outPoint = try root.requiredNumber("op", "root")
        guard outPoint > inPoint else {
            throw .invalidDocument("root.op: out point must be greater than in point")
        }
        let name = try root.string("nm", "root")
        let rawAssets = try root.array("assets", "root") ?? []
        var assets: [LottieAsset] = []
        for (index, rawAsset) in rawAssets.enumerated() {
            assets.append(try parseAsset(rawAsset, index: index))
        }
        guard let rawLayers = try root.array("layers", "root") else {
            throw .invalidDocument("root.layers: missing required array")
        }
        var layers: [LottieLayer] = []
        for (index, rawLayer) in rawLayers.enumerated() {
            layers.append(try parseLayer(rawLayer, context: "layers[\(index)]", defaultIn: inPoint, defaultOut: outPoint))
        }
        try validateAssetReferences(layers: layers, assets: assets)
        return LottieDocument(
            name: name,
            width: width,
            height: height,
            frameRate: frameRate,
            inPoint: inPoint,
            outPoint: outPoint,
            layers: layers,
            assets: assets
        )
    }

    /// Decodes a Lottie JSON document from a UTF-8 string.
    public static func parse(json: String) throws(LottieError) -> LottieDocument {
        guard let data = json.data(using: .utf8) else {
            throw .invalidJSON("input is not valid UTF-8")
        }
        return try parse(data: data)
    }

    // MARK: - Assets and layers

    private static func parseAsset(_ raw: Any, index: Int) throws(LottieError) -> LottieAsset {
        let context = "assets[\(index)]"
        let object = try LottieJSONObject(raw, context)
        let id = try object.requiredString("id", context)
        let name = try object.string("nm", context)
        let width = try object.number("w", context)
        let height = try object.number("h", context)
        let frameRate = try object.number("fr", context)
        let rawLayers = try object.array("layers", context)
        var layers: [LottieLayer] = []
        if let rawLayers {
            for (layerIndex, rawLayer) in rawLayers.enumerated() {
                let layerContext = "\(context).layers[\(layerIndex)]"
                layers.append(try parseLayer(rawLayer, context: layerContext, defaultIn: 0, defaultOut: 1))
            }
        }
        return LottieAsset(
            id: id,
            name: name,
            isPrecomposition: rawLayers != nil,
            width: width,
            height: height,
            frameRate: frameRate,
            layers: layers
        )
    }

    private static func parseLayer(
        _ raw: Any,
        context: String,
        defaultIn: Double,
        defaultOut: Double
    ) throws(LottieError) -> LottieLayer {
        let object = try LottieJSONObject(raw, context)
        guard let type = try object.intValue("ty", context) else {
            throw .invalidDocument("\(context).ty: missing layer type")
        }
        let kind: LottieLayerKind
        switch type {
        case 0: kind = .precomposition
        case 1: kind = .solid
        case 3: kind = .null
        case 4: kind = .shape
        default: kind = .other(type)
        }
        let name = try object.string("nm", context)
        let transform: LottieTransform
        if let rawTransform = try object.object("ks", context) {
            transform = try parseTransform(rawTransform, context: "\(context).ks")
        } else {
            transform = .identity
        }
        let inPoint = try object.number("ip", context) ?? defaultIn
        let outPoint = try object.number("op", context) ?? defaultOut
        guard outPoint > inPoint else {
            throw .invalidDocument("\(context): op must be greater than ip")
        }
        let startTime = try object.number("st", context) ?? 0
        let hidden = try object.boolValue("hd", context) ?? false
        let refId = try object.string("refId", context)
        var shapes: [LottieShapeItem] = []
        var solidColor: LottieColor?
        var solidWidth: Double?
        var solidHeight: Double?
        var precompWidth: Double?
        var precompHeight: Double?
        switch kind {
        case .shape:
            if let rawShapes = try object.array("shapes", context) {
                shapes = try parseShapeItems(rawShapes, context: "\(context).shapes")
            }
        case .precomposition:
            guard let refId, !refId.isEmpty else {
                throw .invalidDocument("\(context).refId: precomposition layer is missing its asset id")
            }
            precompWidth = try object.number("w", context)
            precompHeight = try object.number("h", context)
        case .solid:
            guard let rawColor = object.value("sc") else {
                throw .invalidDocument("\(context).sc: solid layer is missing its color")
            }
            solidColor = try parseColorValue(rawColor, context: "\(context).sc")
            solidWidth = try object.number("sw", context)
            solidHeight = try object.number("sh", context)
        case .null, .other:
            break
        }
        return LottieLayer(
            name: name,
            kind: kind,
            refId: refId,
            startTime: startTime,
            inPoint: inPoint,
            outPoint: outPoint,
            hidden: hidden,
            transform: transform,
            shapes: shapes,
            solidColor: solidColor,
            solidWidth: solidWidth,
            solidHeight: solidHeight,
            precompWidth: precompWidth,
            precompHeight: precompHeight
        )
    }

    /// Missing precompositions are rejected while decoding so callers never
    /// hold a document that can only fail later at render time. Cycles are
    /// tolerated here and reported by the renderer, which knows the stack.
    private static func validateAssetReferences(layers: [LottieLayer], assets: [LottieAsset]) throws(LottieError) {
        var byID: [String: LottieAsset] = [:]
        for asset in assets where byID[asset.id] == nil {
            byID[asset.id] = asset
        }
        var visited: Set<String> = []
        func validate(_ layers: [LottieLayer]) throws(LottieError) {
            for layer in layers where layer.kind == .precomposition {
                let refId = layer.refId ?? ""
                guard let asset = byID[refId], asset.isPrecomposition else {
                    throw .missingAsset(refId)
                }
                guard visited.insert(refId).inserted else { continue }
                try validate(asset.layers)
            }
        }
        try validate(layers)
        for asset in assets where asset.isPrecomposition {
            guard visited.insert(asset.id).inserted else { continue }
            try validate(asset.layers)
        }
    }

    // MARK: - Transform

    static func parseTransform(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieTransform {
        LottieTransform(
            anchor: try parseProperty(object.value("a"), context: "\(context).a") ?? LottieProperty(constant: [0, 0]),
            position: try parsePosition(object, key: "p", context: context) ?? LottieProperty(constant: [0, 0]),
            scale: try parseScale(object, key: "s", context: context) ?? LottieProperty(constant: [100, 100]),
            rotation: try parseProperty(object.value("r"), context: "\(context).r") ?? LottieProperty(constant: [0]),
            opacity: try parseProperty(object.value("o"), context: "\(context).o") ?? LottieProperty(constant: [100])
        )
    }

    /// Parses a position value, including the `{"s": true, "x": ..., "y": ...}`
    /// split-dimensions form where `x` and `y` animate independently.
    static func parsePosition(_ object: LottieJSONObject, key: String, context: String) throws(LottieError) -> LottieProperty? {
        guard let raw = object.value(key) else { return nil }
        if let rawObject = raw as? [String: Any], rawObject["k"] == nil,
           rawObject["x"] != nil || rawObject["y"] != nil {
            let split = try LottieJSONObject(raw, "\(context).\(key)")
            let x = try parseProperty(split.value("x"), context: "\(context).\(key).x") ?? LottieProperty(constant: [0])
            let y = try parseProperty(split.value("y"), context: "\(context).\(key).y") ?? LottieProperty(constant: [0])
            return LottieProperty.combined(x: x, y: y)
        }
        return try parseProperty(raw, context: "\(context).\(key)")
    }

    /// Parses scale and expands a single-component (uniform) scale to two axes
    /// so the renderer never has to special-case it.
    static func parseScale(_ object: LottieJSONObject, key: String, context: String) throws(LottieError) -> LottieProperty? {
        guard let property = try parseProperty(object.value(key), context: "\(context).\(key)") else { return nil }
        guard !property.keyframes.isEmpty, property.keyframes.allSatisfy({ $0.value.count == 1 }) else {
            return property
        }
        let expanded = property.keyframes.map { keyframe -> LottieKeyframe in
            let value = keyframe.value
            let end = keyframe.endValue.flatMap { $0.count == 1 ? [$0[0], $0[0]] : $0 }
            return LottieKeyframe(
                frame: keyframe.frame,
                value: [value[0], value[0]],
                endValue: end,
                hold: keyframe.hold,
                easing: keyframe.easing
            )
        }
        return LottieProperty(keyframes: expanded)
    }

    // MARK: - Properties and keyframes

    /// Parses a static or animated property. Accepts the standard wrapper
    /// `{"a": 0, "k": ...}`, its animated keyframe form, and bare numbers or
    /// number arrays written by hand-authored files.
    static func parseProperty(_ raw: Any?, context: String) throws(LottieError) -> LottieProperty? {
        guard let raw, !(raw is NSNull) else { return nil }
        if raw is String {
            throw .invalidDocument("\(context): expected a number, array or property object")
        }
        if let number = raw as? NSNumber, !LottieJSONObject.isBoolean(raw) {
            return LottieProperty(constant: [try LottieJSONObject.numberValue(number, context)])
        }
        if let array = raw as? [Any], !array.contains(where: { $0 is [String: Any] }) {
            return LottieProperty(constant: try LottieJSONObject.numberArray(array, context))
        }
        let object = try LottieJSONObject(raw, context)
        guard let k = object.value("k") else {
            throw .invalidDocument("\(context).k: missing value")
        }
        if let elements = k as? [Any] {
            if elements.contains(where: { $0 is [String: Any] }) {
                let keyframes = try parseKeyframes(elements, context: "\(context).k")
                guard !keyframes.isEmpty else {
                    throw .invalidDocument("\(context).k: animated property has no keyframes")
                }
                return LottieProperty(keyframes: keyframes)
            }
            if elements.isEmpty, (try object.intValue("a", context) ?? 0) == 1 {
                throw .invalidDocument("\(context).k: animated property has no keyframes")
            }
            return LottieProperty(constant: try LottieJSONObject.numberArray(elements, "\(context).k"))
        }
        if let number = k as? NSNumber, !LottieJSONObject.isBoolean(k) {
            return LottieProperty(constant: [try LottieJSONObject.numberValue(number, "\(context).k")])
        }
        throw .invalidDocument("\(context).k: expected a number or an array")
    }

    private static func parseKeyframes(_ values: [Any], context: String) throws(LottieError) -> [LottieKeyframe] {
        var frames: [Double] = []
        var starts: [[Double]?] = []
        var ends: [[Double]?] = []
        var holds: [Bool] = []
        var easings: [LottieEasing?] = []
        for (index, value) in values.enumerated() {
            let keyframeContext = "\(context)[\(index)]"
            let object = try LottieJSONObject(value, keyframeContext)
            guard let frame = try object.number("t", keyframeContext) else {
                throw .invalidDocument("\(keyframeContext).t: missing keyframe time")
            }
            frames.append(frame)
            starts.append(try parseKeyframeValue(object.value("s"), context: "\(keyframeContext).s"))
            ends.append(try parseKeyframeValue(object.value("e"), context: "\(keyframeContext).e"))
            holds.append(try object.boolValue("h", keyframeContext) ?? false)
            easings.append(try parseEasing(object, context: keyframeContext))
        }
        // Old bodymovin files omit `s` on the final keyframe and put the final
        // value in `e` on the previous keyframe; new files put it in the next
        // `s`. Resolving both forms keeps evaluation branch-free.
        var keyframes: [LottieKeyframe] = []
        for index in frames.indices {
            let start: [Double]
            if let own = starts[index] {
                start = own
            } else if index > 0, let previous = ends[index - 1] ?? starts[index - 1] {
                start = previous
            } else {
                throw .invalidDocument("\(context)[\(index)]: keyframe has no start value")
            }
            keyframes.append(LottieKeyframe(
                frame: frames[index],
                value: start,
                endValue: ends[index],
                hold: holds[index],
                easing: easings[index]
            ))
        }
        return keyframes.sorted { $0.frame < $1.frame }
    }

    private static func parseKeyframeValue(_ raw: Any?, context: String) throws(LottieError) -> [Double]? {
        guard let raw, !(raw is NSNull) else { return nil }
        return try LottieJSONObject.numberArray(raw, context)
    }

    private static func parseEasing(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieEasing? {
        guard let rawOut = object.value("o"), let rawIn = object.value("i") else { return nil }
        let outObject = try LottieJSONObject(rawOut, "\(context).o")
        let inObject = try LottieJSONObject(rawIn, "\(context).i")
        let outX = try outObject.numberArray("x", "\(context).o") ?? []
        let outY = try outObject.numberArray("y", "\(context).o") ?? []
        let inX = try inObject.numberArray("x", "\(context).i") ?? []
        let inY = try inObject.numberArray("y", "\(context).i") ?? []
        guard !outX.isEmpty, !outY.isEmpty, !inX.isEmpty, !inY.isEmpty else { return nil }
        return LottieEasing(outX: outX, outY: outY, inX: inX, inY: inY)
    }

    // MARK: - Colors and helpers

    /// Parses a solid layer color, which bodymovin stores as a hex string but
    /// some exporters write as an `[r, g, b]` array.
    static func parseColorValue(_ raw: Any, context: String) throws(LottieError) -> LottieColor {
        if let string = raw as? String {
            guard let color = LottieColor(hex: string) else {
                throw .invalidDocument("\(context): invalid hex color '\(string)'")
            }
            return color
        }
        let numbers = try LottieJSONObject.numberArray(raw, context)
        guard let first = numbers.first else {
            throw .invalidDocument("\(context): expected a non-empty color")
        }
        return LottieColor(
            red: first,
            green: numbers.count > 1 ? numbers[1] : first,
            blue: numbers.count > 2 ? numbers[2] : first,
            alpha: numbers.count > 3 ? numbers[3] : 1
        )
    }

    private static func integer(_ object: LottieJSONObject, key: String, context: String) throws(LottieError) -> Int {
        guard let value = try object.number(key, context) else {
            throw .invalidDocument("\(context).\(key): missing required number")
        }
        guard value == value.rounded(), abs(value) <= 1_000_000_000 else {
            throw .invalidDocument("\(context).\(key): expected an integer")
        }
        return Int(value)
    }
}

/// Thin typed wrapper over a JSON object so every accessor reports a useful
/// context path and rejects booleans masquerading as numbers.
struct LottieJSONObject {
    let raw: [String: Any]

    init(_ value: Any, _ context: String) throws(LottieError) {
        guard let raw = value as? [String: Any] else {
            throw .invalidDocument("\(context): expected a JSON object")
        }
        self.raw = raw
    }

    func value(_ key: String) -> Any? {
        guard let value = raw[key], !(value is NSNull) else { return nil }
        return value
    }

    func string(_ key: String, _ context: String) throws(LottieError) -> String? {
        guard let value = value(key) else { return nil }
        guard let string = value as? String else {
            throw .invalidDocument("\(context).\(key): expected a string")
        }
        return string
    }

    func requiredString(_ key: String, _ context: String) throws(LottieError) -> String {
        guard let string = try string(key, context) else {
            throw .invalidDocument("\(context).\(key): missing required string")
        }
        return string
    }

    func number(_ key: String, _ context: String) throws(LottieError) -> Double? {
        guard let value = value(key) else { return nil }
        return try Self.numberValue(value, "\(context).\(key)")
    }

    func requiredNumber(_ key: String, _ context: String) throws(LottieError) -> Double {
        guard let number = try number(key, context) else {
            throw .invalidDocument("\(context).\(key): missing required number")
        }
        return number
    }

    func intValue(_ key: String, _ context: String) throws(LottieError) -> Int? {
        guard let value = value(key) else { return nil }
        let number = try Self.numberValue(value, "\(context).\(key)")
        guard number == number.rounded(), abs(number) <= 1_000_000_000 else {
            throw .invalidDocument("\(context).\(key): expected an integer")
        }
        return Int(number)
    }

    func boolValue(_ key: String, _ context: String) throws(LottieError) -> Bool? {
        guard let value = value(key) else { return nil }
        if Self.isBoolean(value), let bool = value as? Bool {
            return bool
        }
        if let number = value as? NSNumber, !Self.isBoolean(value) {
            return number.doubleValue != 0
        }
        throw .invalidDocument("\(context).\(key): expected a boolean")
    }

    func array(_ key: String, _ context: String) throws(LottieError) -> [Any]? {
        guard let value = value(key) else { return nil }
        guard let array = value as? [Any] else {
            throw .invalidDocument("\(context).\(key): expected an array")
        }
        return array
    }

    func object(_ key: String, _ context: String) throws(LottieError) -> LottieJSONObject? {
        guard let value = value(key) else { return nil }
        return try LottieJSONObject(value, "\(context).\(key)")
    }

    func numberArray(_ key: String, _ context: String) throws(LottieError) -> [Double]? {
        guard let value = value(key) else { return nil }
        return try Self.numberArray(value, "\(context).\(key)")
    }

    static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    static func numberValue(_ value: Any, _ context: String) throws(LottieError) -> Double {
        guard let number = value as? NSNumber, !isBoolean(value) else {
            throw .invalidDocument("\(context): expected a number")
        }
        let double = number.doubleValue
        guard double.isFinite else {
            throw .invalidDocument("\(context): expected a finite number")
        }
        return double
    }

    static func numberArray(_ value: Any, _ context: String) throws(LottieError) -> [Double] {
        if let number = value as? NSNumber, !isBoolean(value) {
            return [try numberValue(number, context)]
        }
        guard let array = value as? [Any] else {
            throw .invalidDocument("\(context): expected a number or an array of numbers")
        }
        var result: [Double] = []
        result.reserveCapacity(array.count)
        for item in array {
            result.append(try numberValue(item, context))
        }
        return result
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length identifier_name type_body_length
