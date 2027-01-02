// swiftlint:disable cyclomatic_complexity identifier_name type_body_length
import CoreGraphics
import Foundation

/// A flattened shape outline in the local space of its shape group. `closed`
/// contours include the segment from the last point back to the first.
struct LottieContour: Equatable {
    var points: [CGPoint]
    var closed: Bool
}

/// Builds flattened contours from Lottie shape data and applies trim paths.
///
/// Shapes are flattened to polylines before trimming so path length is
/// well-defined and every shape family shares one deterministic trim
/// implementation. Flattening is dense enough that fill/stroke edges stay
/// smooth at typical Lottie sizes.
enum LottieGeometry {
    // MARK: - Shape contours

    static func rectangle(center: CGPoint, size: CGSize, radius: CGFloat, reversed: Bool) -> [LottieContour] {
        let width = Double(size.width)
        let height = Double(size.height)
        guard width > 0, height > 0 else { return [] }
        let centerX = Double(center.x)
        let centerY = Double(center.y)
        let minX = centerX - width / 2
        let maxX = centerX + width / 2
        let minY = centerY - height / 2
        let maxY = centerY + height / 2
        let corner = min(max(Double(radius), 0), min(width, height) / 2)
        var points: [CGPoint] = []
        if corner <= 1e-6 {
            points = [
                CGPoint(x: minX, y: minY),
                CGPoint(x: maxX, y: minY),
                CGPoint(x: maxX, y: maxY),
                CGPoint(x: minX, y: maxY)
            ]
        } else {
            let arcSteps = 8
            func appendArc(centerX: Double, centerY: Double, from startAngle: Double, to endAngle: Double) {
                for step in 0...arcSteps {
                    let angle = startAngle + (endAngle - startAngle) * Double(step) / Double(arcSteps)
                    points.append(CGPoint(x: centerX + corner * cos(angle), y: centerY + corner * sin(angle)))
                }
            }
            // Clockwise in Lottie's y-down space, starting on the top edge.
            points.append(CGPoint(x: minX + corner, y: minY))
            points.append(CGPoint(x: maxX - corner, y: minY))
            appendArc(centerX: maxX - corner, centerY: minY + corner, from: -.pi / 2, to: 0)
            points.append(CGPoint(x: maxX, y: maxY - corner))
            appendArc(centerX: maxX - corner, centerY: maxY - corner, from: 0, to: .pi / 2)
            points.append(CGPoint(x: minX + corner, y: maxY))
            appendArc(centerX: minX + corner, centerY: maxY - corner, from: .pi / 2, to: .pi)
            points.append(CGPoint(x: minX, y: minY + corner))
            appendArc(centerX: minX + corner, centerY: minY + corner, from: .pi, to: 3 * .pi / 2)
        }
        points = deduplicated(points)
        if reversed { points.reverse() }
        return [LottieContour(points: points, closed: true)]
    }

    static func ellipse(center: CGPoint, size: CGSize, reversed: Bool) -> [LottieContour] {
        let width = Double(size.width)
        let height = Double(size.height)
        guard width > 0, height > 0 else { return [] }
        let centerX = Double(center.x)
        let centerY = Double(center.y)
        let radiusX = width / 2
        let radiusY = height / 2
        let steps = 64
        var points: [CGPoint] = []
        points.reserveCapacity(steps)
        // Start at the top and sweep clockwise in y-down space.
        for step in 0..<steps {
            let angle = -Double.pi / 2 + 2 * Double.pi * Double(step) / Double(steps)
            points.append(CGPoint(x: centerX + radiusX * cos(angle), y: centerY + radiusY * sin(angle)))
        }
        if reversed { points.reverse() }
        return [LottieContour(points: points, closed: true)]
    }

    static func path(_ path: LottieBezierPath, reversed: Bool) -> [LottieContour] {
        let count = path.vertices.count
        guard count >= 2 else { return [] }
        var vertices = path.vertices
        var inTangents = normalizedTangents(path.inTangents, count: count)
        var outTangents = normalizedTangents(path.outTangents, count: count)
        if reversed {
            // Walking the same curve backwards swaps control points, so the
            // outgoing tangent becomes the previous vertex's incoming tangent.
            let oldIn = inTangents
            let oldOut = outTangents
            vertices.reverse()
            inTangents = Array(oldOut.reversed())
            outTangents = Array(oldIn.reversed())
        }
        let segmentCount = path.closed ? count : count - 1
        let steps = 16
        var points: [CGPoint] = [CGPoint(x: vertices[0].x, y: vertices[0].y)]
        for segment in 0..<segmentCount {
            let next = (segment + 1) % count
            let start = CGPoint(x: vertices[segment].x, y: vertices[segment].y)
            let end = CGPoint(x: vertices[next].x, y: vertices[next].y)
            let outgoing = outTangents[segment]
            let incoming = inTangents[next]
            let control1 = CGPoint(x: vertices[segment].x + outgoing.x, y: vertices[segment].y + outgoing.y)
            let control2 = CGPoint(x: vertices[next].x + incoming.x, y: vertices[next].y + incoming.y)
            let isLinear = outgoing.x == 0 && outgoing.y == 0 && incoming.x == 0 && incoming.y == 0
            let closesContour = path.closed && segment == segmentCount - 1
            if isLinear {
                if !closesContour { points.append(end) }
            } else {
                for step in 1...steps {
                    if closesContour && step == steps { continue }
                    let t = Double(step) / Double(steps)
                    points.append(cubicPoint(start, control1, control2, end, t))
                }
            }
        }
        var contour = LottieContour(points: deduplicated(points), closed: path.closed)
        if contour.closed, let first = contour.points.first, let last = contour.points.last,
           distance(first, last) < 1e-9 {
            contour.points.removeLast()
        }
        return contour.points.count >= 2 ? [contour] : []
    }

    // MARK: - Trim paths

    /// Applies one trim path. `start`/`end` are percentages and `offset` is in
    /// degrees; a range that runs past 100% wraps around the contour(s).
    static func trim(
        _ contours: [LottieContour],
        start: Double,
        end: Double,
        offset: Double,
        mode: LottieTrimMode
    ) -> [LottieContour] {
        guard !contours.isEmpty else { return [] }
        let lower = min(max(min(start, end) / 100, 0), 1)
        let upper = min(max(max(start, end) / 100, 0), 1)
        let length = upper - lower
        if length <= 1e-9 { return [] }
        if length >= 1 - 1e-9 { return contours }
        let turn = normalizedTurn(lower + offset / 360)
        switch mode {
        case .parallel:
            return contours.flatMap { trimContour($0, start: turn, length: length) }
        case .sequential:
            return trimSequential(contours, start: turn, length: length)
        }
    }

    private static func trimContour(_ contour: LottieContour, start: Double, length: Double) -> [LottieContour] {
        let total = totalLength(contour)
        guard total > 1e-9 else { return [] }
        let from = start * total
        let to = (start + length) * total
        if to <= total + 1e-9 {
            guard let piece = extract(contour, from: from, to: min(to, total), totalLength: total) else { return [] }
            return [piece]
        }
        let tail = extract(contour, from: from, to: total, totalLength: total)
        let head = extract(contour, from: 0, to: to - total, totalLength: total)
        if contour.closed, let tail, let head {
            // A wrapped range on a closed contour is one continuous piece
            // crossing the contour's start point, not two separate strokes.
            var points = tail.points
            points.append(contentsOf: head.points.dropFirst())
            if points.count >= 2 { return [LottieContour(points: points, closed: false)] }
            return []
        }
        return [tail, head].compactMap { $0 }
    }

    private static func trimSequential(_ contours: [LottieContour], start: Double, length: Double) -> [LottieContour] {
        let lengths = contours.map { totalLength($0) }
        let total = lengths.reduce(0, +)
        guard total > 1e-9 else { return [] }
        let from = start * total
        let to = (start + length) * total
        var result: [LottieContour] = []
        if to <= total + 1e-9 {
            result.append(contentsOf: extractSequential(contours, lengths: lengths, from: from, to: min(to, total)))
        } else {
            result.append(contentsOf: extractSequential(contours, lengths: lengths, from: from, to: total))
            result.append(contentsOf: extractSequential(contours, lengths: lengths, from: 0, to: to - total))
        }
        return result
    }

    private static func extractSequential(
        _ contours: [LottieContour],
        lengths: [Double],
        from: Double,
        to: Double
    ) -> [LottieContour] {
        var result: [LottieContour] = []
        var offset = 0.0
        for (index, contour) in contours.enumerated() {
            let contourLength = lengths[index]
            defer { offset += contourLength }
            guard contourLength > 1e-9 else { continue }
            let overlapStart = max(from, offset)
            let overlapEnd = min(to, offset + contourLength)
            guard overlapEnd > overlapStart + 1e-12 else { continue }
            if overlapStart <= offset + 1e-9, overlapEnd >= offset + contourLength - 1e-9 {
                result.append(contour)
            } else if let piece = extract(contour, from: overlapStart - offset, to: overlapEnd - offset, totalLength: contourLength) {
                result.append(piece)
            }
        }
        return result
    }

    /// Samples the part of a contour between two arc-length positions. A range
    /// covering a whole closed contour keeps it closed so joins stay intact.
    private static func extract(
        _ contour: LottieContour,
        from: Double,
        to: Double,
        totalLength: Double
    ) -> LottieContour? {
        let points = polyline(contour)
        guard points.count >= 2, totalLength > 1e-9 else { return nil }
        let start = max(0, min(totalLength, from))
        let end = max(start, min(totalLength, to))
        if end - start <= 1e-9 { return nil }
        if contour.closed, start <= 1e-9, end >= totalLength - 1e-9 { return contour }
        var result: [CGPoint] = []
        var travelled = 0.0
        for index in 1..<points.count {
            let startPoint = points[index - 1]
            let endPoint = points[index]
            let segment = distance(startPoint, endPoint)
            guard segment > 1e-12 else { continue }
            let segmentStart = travelled
            let segmentEnd = travelled + segment
            travelled = segmentEnd
            if segmentEnd <= start + 1e-12 { continue }
            if segmentStart >= end - 1e-12 { break }
            let localStart = max(start, segmentStart) - segmentStart
            let localEnd = min(end, segmentEnd) - segmentStart
            let t0 = localStart / segment
            let t1 = localEnd / segment
            let first = CGPoint(
                x: Double(startPoint.x) + Double(endPoint.x - startPoint.x) * t0,
                y: Double(startPoint.y) + Double(endPoint.y - startPoint.y) * t0
            )
            let last = CGPoint(
                x: Double(startPoint.x) + Double(endPoint.x - startPoint.x) * t1,
                y: Double(startPoint.y) + Double(endPoint.y - startPoint.y) * t1
            )
            if result.isEmpty { result.append(first) }
            if let previous = result.last, distance(previous, last) < 1e-9 {
                // The interval ended exactly on the previous segment's end.
            } else {
                result.append(last)
            }
            if segmentEnd >= end - 1e-12 { break }
        }
        guard result.count >= 2 else { return nil }
        return LottieContour(points: result, closed: false)
    }

    // MARK: - Helpers

    private static func polyline(_ contour: LottieContour) -> [CGPoint] {
        guard contour.closed, let first = contour.points.first, let last = contour.points.last else {
            return contour.points
        }
        if abs(first.x - last.x) < 1e-9, abs(first.y - last.y) < 1e-9 { return contour.points }
        return contour.points + [first]
    }

    private static func totalLength(_ contour: LottieContour) -> Double {
        let points = polyline(contour)
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += distance(points[index - 1], points[index])
        }
        return total
    }

    private static func normalizedTurn(_ turn: Double) -> Double {
        let remainder = turn.truncatingRemainder(dividingBy: 1)
        return remainder < 0 ? remainder + 1 : remainder
    }

    private static func normalizedTangents(_ tangents: [LottiePoint], count: Int) -> [LottiePoint] {
        if tangents.count == count { return tangents }
        if tangents.count > count { return Array(tangents.prefix(count)) }
        return tangents + Array(repeating: LottiePoint(x: 0, y: 0), count: count - tangents.count)
    }

    private static func cubicPoint(_ start: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ end: CGPoint, _ t: Double) -> CGPoint {
        let inverse = 1 - t
        let a = inverse * inverse * inverse
        let b = 3 * inverse * inverse * t
        let c = 3 * inverse * t * t
        let d = t * t * t
        return CGPoint(
            x: a * Double(start.x) + b * Double(c1.x) + c * Double(c2.x) + d * Double(end.x),
            y: a * Double(start.y) + b * Double(c1.y) + c * Double(c2.y) + d * Double(end.y)
        )
    }

    private static func deduplicated(_ points: [CGPoint]) -> [CGPoint] {
        var result: [CGPoint] = []
        result.reserveCapacity(points.count)
        for point in points {
            if let last = result.last, abs(last.x - point.x) < 1e-9, abs(last.y - point.y) < 1e-9 {
                continue
            }
            result.append(point)
        }
        return result
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(b.x - a.x)
        let dy = Double(b.y - a.y)
        return (dx * dx + dy * dy).squareRoot()
    }
}
// swiftlint:enable cyclomatic_complexity identifier_name type_body_length
