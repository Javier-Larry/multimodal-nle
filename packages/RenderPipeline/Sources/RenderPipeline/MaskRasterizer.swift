import Foundation
import TimelineCore

/// A single-channel alpha map produced from one clip's mask list.
///
/// Masks are rasterized on the CPU once per build so preview and export sample
/// exactly the same coverage, and the render callback never recomputes geometry.
/// The map is square because masks live in normalized clip coordinates; sampling
/// uses normalized texture coordinates, so the aspect ratio of the picture does
/// not distort the shape.
public struct MaskCoverage: Sendable, Equatable {
    /// Stable identity for the renderer's texture cache. Two rasterizations of
    /// the same masks intentionally get different IDs: builds are rare and a
    /// fresh texture is cheaper than hashing a quarter-megabyte buffer.
    public let id: UUID
    public let size: Int
    public let bytes: [UInt8]

    public init(id: UUID = UUID(), size: Int, bytes: [UInt8]) {
        self.id = id
        self.size = size
        self.bytes = bytes
    }

    /// Coverage in `0...1` at a pixel; mostly useful for tests.
    public func value(column: Int, row: Int) -> Double {
        guard
            size > 0,
            column >= 0, column < size,
            row >= 0, row < size
        else {
            return 0
        }
        return Double(bytes[row * size + column]) / 255
    }
}

/// Turns polygon masks into coverage maps.
public enum MaskRasterizer {
    /// 512² is enough for feathered edges without making build time visible.
    public static let defaultSize = 512

    /// Returns nil when the clip has no masks, which keeps the shader on its
    /// fast path. Multiple masks multiply, matching the usual "intersection of
    /// windows" behavior in color-grading tools.
    public static func coverage(
        masks: [ClipMask],
        size: Int = defaultSize
    ) -> MaskCoverage? {
        guard !masks.isEmpty, size > 0 else {
            return nil
        }
        var values = [Float](repeating: 1, count: size * size)
        let step = 1 / Double(size)
        for mask in masks {
            apply(mask, to: &values, size: size, step: step)
        }

        var bytes = [UInt8](repeating: 0, count: values.count)
        for index in values.indices {
            let clamped = min(max(values[index], 0), 1)
            bytes[index] = UInt8((clamped * 255).rounded())
        }
        return MaskCoverage(size: size, bytes: bytes)
    }

    /// Chaikin corner cutting: each edge becomes two points at 1/4 and 3/4.
    /// Three iterations approximate a rounded bezier outline without storing
    /// control handles in the model.
    private static func smoothed(
        _ polygon: [(x: Double, y: Double)]
    ) -> [(x: Double, y: Double)] {
        guard polygon.count >= 3 else { return polygon }
        var result: [(x: Double, y: Double)] = []
        result.reserveCapacity(polygon.count * 2)
        for index in polygon.indices {
            let current = polygon[index]
            let next = polygon[(index + 1) % polygon.count]
            result.append((
                x: current.x * 0.75 + next.x * 0.25,
                y: current.y * 0.75 + next.y * 0.25
            ))
            result.append((
                x: current.x * 0.25 + next.x * 0.75,
                y: current.y * 0.25 + next.y * 0.75
            ))
        }
        return result
    }

    private static func apply(
        _ mask: ClipMask,
        to values: inout [Float],
        size: Int,
        step: Double
    ) {
        var polygon = mask.points.map { (x: $0.x, y: $0.y) }
        let iterations = Int((mask.smoothing * 3).rounded())
        for _ in 0..<iterations {
            polygon = smoothed(polygon)
        }
        for row in 0..<size {
            let pointY = (Double(row) + 0.5) * step
            for column in 0..<size {
                let pointX = (Double(column) + 0.5) * step
                let isInside = contains(polygon, pointX, pointY)
                var alpha: Float
                if mask.feather > 0 {
                    // Positive inside; half coverage exactly on the edge gives
                    // the feather a symmetric ramp without halving the shape.
                    let distance = signedDistance(
                        polygon,
                        pointX,
                        pointY,
                        isInside: isInside
                    )
                    alpha = Float(
                        min(max(distance / mask.feather + 0.5, 0), 1)
                    )
                } else {
                    alpha = isInside ? 1 : 0
                }
                if mask.isInverted {
                    alpha = 1 - alpha
                }
                let index = row * size + column
                values[index] *= alpha
            }
        }
    }

    /// Ray casting: a point is inside when a rightward ray crosses an odd
    /// number of edges. Works for concave polygons and self-touching shapes.
    private static func contains(
        _ polygon: [(x: Double, y: Double)],
        _ pointX: Double,
        _ pointY: Double
    ) -> Bool {
        var isInside = false
        var previous = polygon[polygon.count - 1]
        for current in polygon {
            let crosses = (current.y > pointY) != (previous.y > pointY)
            if crosses {
                let slope = (previous.x - current.x)
                    * (pointY - current.y)
                    / (previous.y - current.y)
                    + current.x
                if pointX < slope {
                    isInside.toggle()
                }
            }
            previous = current
        }
        return isInside
    }

    private static func signedDistance(
        _ polygon: [(x: Double, y: Double)],
        _ pointX: Double,
        _ pointY: Double,
        isInside: Bool
    ) -> Double {
        var best = Double.greatestFiniteMagnitude
        var previous = polygon[polygon.count - 1]
        for current in polygon {
            best = min(
                best,
                distanceToSegment(
                    pointX,
                    pointY,
                    current,
                    previous
                )
            )
            previous = current
        }
        return isInside ? best : -best
    }

    private static func distanceToSegment(
        _ pointX: Double,
        _ pointY: Double,
        _ start: (x: Double, y: Double),
        _ end: (x: Double, y: Double)
    ) -> Double {
        let deltaX = end.x - start.x
        let deltaY = end.y - start.y
        let lengthSquared = deltaX * deltaX + deltaY * deltaY
        guard lengthSquared > 0 else {
            return hypot(pointX - start.x, pointY - start.y)
        }
        let projection = ((pointX - start.x) * deltaX
            + (pointY - start.y) * deltaY) / lengthSquared
        let clamped = min(max(projection, 0), 1)
        let nearestX = start.x + clamped * deltaX
        let nearestY = start.y + clamped * deltaY
        return hypot(pointX - nearestX, pointY - nearestY)
    }
}
