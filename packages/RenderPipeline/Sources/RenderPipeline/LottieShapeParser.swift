// swiftlint:disable cyclomatic_complexity identifier_name
import Foundation

extension LottieParser {
    /// Parses a shape layer's `shapes` array. A root-level `tr` item transforms
    /// every sibling, so it is wrapped in a synthetic group; inside a real
    /// group (`gr`) the `tr` becomes the group's own transform instead.
    static func parseShapeItems(_ values: [Any], context: String) throws(LottieError) -> [LottieShapeItem] {
        let (items, transform) = try parseShapeList(values, context: context)
        guard let transform, !items.isEmpty else { return items }
        return [.group(LottieShapeGroup(name: nil, items: items, transform: transform))]
    }

    private static func parseShapeList(
        _ values: [Any],
        context: String
    ) throws(LottieError) -> (items: [LottieShapeItem], transform: LottieTransform?) {
        var items: [LottieShapeItem] = []
        var transform: LottieTransform?
        for (index, value) in values.enumerated() {
            let itemContext = "\(context)[\(index)]"
            let object = try LottieJSONObject(value, itemContext)
            let type = try object.requiredString("ty", itemContext)
            if try object.boolValue("hd", itemContext) == true { continue }
            switch type {
            case "gr":
                items.append(.group(try parseGroup(object, context: itemContext)))
            case "rc":
                items.append(.rectangle(try parseRectangle(object, context: itemContext)))
            case "el":
                items.append(.ellipse(try parseEllipse(object, context: itemContext)))
            case "sh":
                items.append(.path(try parsePathShape(object, context: itemContext)))
            case "fl":
                items.append(.fill(try parseFill(object, context: itemContext)))
            case "st":
                items.append(.stroke(try parseStroke(object, context: itemContext)))
            case "tm":
                items.append(.trim(try parseTrimPath(object, context: itemContext)))
            case "tr":
                transform = try parseTransform(object, context: itemContext)
            default:
                // Gradients, repeaters, polystars, round corners, merge paths
                // and other modifiers are outside the supported subset.
                continue
            }
        }
        return (items, transform)
    }

    private static func parseGroup(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieShapeGroup {
        let name = try object.string("nm", context)
        let rawItems = try object.array("it", context) ?? []
        let (items, transform) = try parseShapeList(rawItems, context: "\(context).it")
        return LottieShapeGroup(name: name, items: items, transform: transform ?? .identity)
    }

    private static func parseRectangle(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieRectangle {
        LottieRectangle(
            name: try object.string("nm", context),
            position: try parsePosition(object, key: "p", context: context) ?? LottieProperty(constant: [0, 0]),
            size: try parseProperty(object.value("s"), context: "\(context).s") ?? LottieProperty(constant: [0, 0]),
            roundness: try parseProperty(object.value("r"), context: "\(context).r") ?? LottieProperty(constant: [0]),
            reversed: (try object.intValue("d", context) ?? 1) == 3
        )
    }

    private static func parseEllipse(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieEllipse {
        LottieEllipse(
            name: try object.string("nm", context),
            position: try parsePosition(object, key: "p", context: context) ?? LottieProperty(constant: [0, 0]),
            size: try parseProperty(object.value("s"), context: "\(context).s") ?? LottieProperty(constant: [0, 0]),
            reversed: (try object.intValue("d", context) ?? 1) == 3
        )
    }

    private static func parsePathShape(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottiePathShape {
        let name = try object.string("nm", context)
        let reversed = (try object.intValue("d", context) ?? 1) == 3
        guard let raw = object.value("ks") else {
            throw .invalidDocument("\(context).ks: missing path data")
        }
        let ks = try LottieJSONObject(raw, "\(context).ks")
        guard var value = ks.value("k") else {
            throw .invalidDocument("\(context).ks.k: missing path value")
        }
        // Keyframes wrap the path in an array; the first keyframe keeps the
        // shape visible, as animated path data is outside the supported subset.
        if let elements = value as? [Any] {
            if let first = elements.first as? [String: Any] {
                if let start = first["s"] {
                    value = start
                } else if first["v"] != nil {
                    value = first
                } else {
                    throw .invalidDocument("\(context).ks.k[0]: unsupported animated path data")
                }
            } else if let first = elements.first {
                value = first
            }
        }
        if let paths = value as? [Any], let first = paths.first {
            value = first
        }
        let pathObject = try LottieJSONObject(value, "\(context).ks.k")
        return LottiePathShape(name: name, path: try parseBezierPath(pathObject, context: "\(context).ks.k"), reversed: reversed)
    }

    private static func parseBezierPath(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieBezierPath {
        let vertices = try parsePoints(object.value("v"), context: "\(context).v") ?? []
        let inTangents = try parsePoints(object.value("i"), context: "\(context).i") ?? []
        let outTangents = try parsePoints(object.value("o"), context: "\(context).o") ?? []
        let closed = try object.boolValue("c", context) ?? false
        return LottieBezierPath(
            vertices: vertices,
            inTangents: padded(inTangents, to: vertices.count),
            outTangents: padded(outTangents, to: vertices.count),
            closed: closed
        )
    }

    private static func parsePoints(_ raw: Any?, context: String) throws(LottieError) -> [LottiePoint]? {
        guard let raw, !(raw is NSNull) else { return nil }
        guard let array = raw as? [Any] else {
            throw .invalidDocument("\(context): expected an array of points")
        }
        var points: [LottiePoint] = []
        points.reserveCapacity(array.count)
        for item in array {
            let numbers = try LottieJSONObject.numberArray(item, context)
            guard numbers.count >= 2 else {
                throw .invalidDocument("\(context): each point needs at least two numbers")
            }
            points.append(LottiePoint(x: numbers[0], y: numbers[1]))
        }
        return points
    }

    private static func padded(_ points: [LottiePoint], to count: Int) -> [LottiePoint] {
        if points.count == count { return points }
        if points.count > count { return Array(points.prefix(count)) }
        return points + Array(repeating: LottiePoint(x: 0, y: 0), count: count - points.count)
    }

    private static func parseFill(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieFill {
        LottieFill(
            name: try object.string("nm", context),
            color: try parseProperty(object.value("c"), context: "\(context).c") ?? LottieProperty(constant: [0, 0, 0, 1]),
            opacity: try parseProperty(object.value("o"), context: "\(context).o") ?? LottieProperty(constant: [100]),
            evenOdd: (try object.intValue("r", context) ?? 1) == 2
        )
    }

    private static func parseStroke(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieStroke {
        let capValue = try object.intValue("lc", context) ?? LottieLineCap.butt.rawValue
        let joinValue = try object.intValue("lj", context) ?? LottieLineJoin.miter.rawValue
        return LottieStroke(
            name: try object.string("nm", context),
            color: try parseProperty(object.value("c"), context: "\(context).c") ?? LottieProperty(constant: [0, 0, 0, 1]),
            opacity: try parseProperty(object.value("o"), context: "\(context).o") ?? LottieProperty(constant: [100]),
            width: try parseProperty(object.value("w"), context: "\(context).w") ?? LottieProperty(constant: [1]),
            lineCap: LottieLineCap(rawValue: capValue) ?? .butt,
            lineJoin: LottieLineJoin(rawValue: joinValue) ?? .miter,
            miterLimit: try object.number("ml", context) ?? 4
        )
    }

    private static func parseTrimPath(_ object: LottieJSONObject, context: String) throws(LottieError) -> LottieTrimPath {
        LottieTrimPath(
            name: try object.string("nm", context),
            start: try parseProperty(object.value("s"), context: "\(context).s") ?? LottieProperty(constant: [0]),
            end: try parseProperty(object.value("e"), context: "\(context).e") ?? LottieProperty(constant: [100]),
            offset: try parseProperty(object.value("o"), context: "\(context).o") ?? LottieProperty(constant: [0]),
            mode: (try object.intValue("m", context) ?? 1) == 2 ? .sequential : .parallel
        )
    }
}
// swiftlint:enable cyclomatic_complexity identifier_name
