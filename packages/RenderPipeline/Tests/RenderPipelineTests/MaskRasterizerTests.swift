import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func maskPoints(_ values: [(Double, Double)]) throws -> [MaskPoint] {
    try values.map { try MaskPoint(x: $0.0, y: $0.1) }
}

private func fullFrame() throws -> [MaskPoint] {
    try maskPoints([(0, 0), (1, 0), (1, 1), (0, 1)])
}

private func triangle() throws -> [MaskPoint] {
    try maskPoints([(0.1, 0.1), (0.9, 0.1), (0.5, 0.9)])
}

/// Pixel centers sit at `(index + 0.5) / size`, so 0.5 maps to the middle
/// pixel pair of an even grid.
private func center(_ size: Int) -> Int { size / 2 }

@Suite("Mask rasterizer")
struct MaskRasterizerTests {
    @Test("no masks means no texture")
    func emptyMasks() {
        #expect(MaskRasterizer.coverage(masks: []) == nil)
        #expect(MaskRasterizer.coverage(masks: [], size: 0) == nil)
    }

    @Test("a full-frame mask covers every pixel")
    func fullFrameCoverage() throws {
        let mask = try ClipMask(points: try fullFrame())
        let coverage = try #require(
            MaskRasterizer.coverage(masks: [mask], size: 32)
        )
        #expect(coverage.size == 32)
        #expect(coverage.bytes.count == 32 * 32)
        #expect(coverage.bytes.allSatisfy { $0 == 255 })
    }

    @Test("a polygon fills its inside and leaves the outside empty")
    func polygonCoverage() throws {
        let mask = try ClipMask(points: try triangle())
        let coverage = try #require(
            MaskRasterizer.coverage(masks: [mask], size: 64)
        )
        let middle = center(64)

        #expect(coverage.value(column: middle, row: middle) == 1)
        #expect(coverage.value(column: 1, row: 1) == 0)
        #expect(coverage.value(column: 62, row: 62) == 0)
        #expect(coverage.value(column: middle, row: 10) == 1)
    }

    @Test("inversion flips coverage")
    func invertedCoverage() throws {
        let mask = try ClipMask(points: try triangle(), isInverted: true)
        let coverage = try #require(
            MaskRasterizer.coverage(masks: [mask], size: 64)
        )
        #expect(coverage.value(column: center(64), row: center(64)) < 0.01)
        #expect(coverage.value(column: 1, row: 1) > 0.99)
    }

    @Test("feather produces a soft edge")
    func featheredEdge() throws {
        // Left half of the frame; the edge runs down x = 0.5.
        let mask = try ClipMask(
            points: try maskPoints([(0, 0), (0.5, 0), (0.5, 1), (0, 1)]),
            feather: 0.1
        )
        let size = 128
        let coverage = try #require(
            MaskRasterizer.coverage(masks: [mask], size: size)
        )
        let row = center(size)
        let justInside = coverage.value(column: 58, row: row)
        let justOutside = coverage.value(column: 67, row: row)

        #expect(coverage.value(column: 10, row: row) > 0.99)
        #expect(justInside > 0.4 && justInside < 1)
        #expect(justOutside > 0 && justOutside < 0.4)
        #expect(coverage.value(column: 120, row: row) < 0.01)
    }

    @Test("multiple masks multiply into an intersection")
    func masksMultiply() throws {
        let left = try ClipMask(
            points: try maskPoints([(0, 0), (0.5, 0), (0.5, 1), (0, 1)])
        )
        let right = try ClipMask(
            points: try maskPoints([(0.6, 0), (1, 0), (1, 1), (0.6, 1)])
        )
        let coverage = try #require(
            MaskRasterizer.coverage(masks: [left, right], size: 64)
        )
        #expect(coverage.bytes.allSatisfy { $0 == 0 })

        let overlap = try ClipMask(
            points: try maskPoints([(0.4, 0), (1, 0), (1, 1), (0.4, 1)])
        )
        let overlapCoverage = try #require(
            MaskRasterizer.coverage(masks: [left, overlap], size: 64)
        )
        let row = center(64)
        #expect(overlapCoverage.value(column: 10, row: row) == 0)
        #expect(overlapCoverage.value(column: 28, row: row) == 1)
        #expect(overlapCoverage.value(column: 40, row: row) == 0)
    }
}

@Suite("Smooth mask rasterizer")
struct SmoothMaskRasterizerTests {
    @Test("smoothing rounds a sharp corner")
    func roundsCorner() throws {
        let points = try [
            MaskPoint(x: 0.1, y: 0.1),
            MaskPoint(x: 0.9, y: 0.1),
            MaskPoint(x: 0.5, y: 0.9)
        ]
        let sharp = try ClipMask(points: points)
        let smooth = try ClipMask(points: points, smoothing: 1)
        let sharpCoverage = try #require(
            MaskRasterizer.coverage(masks: [sharp], size: 64)
        )
        let smoothCoverage = try #require(
            MaskRasterizer.coverage(masks: [smooth], size: 64)
        )
        let corner = sharpCoverage.value(column: 10, row: 12)
        #expect(corner > 0.5)
        #expect(smoothCoverage.value(column: 10, row: 12) < corner)
        #expect(smoothCoverage.value(column: 32, row: 32) > 0.99)
    }
}

@Suite("Bezier mask rasterizer")
struct BezierMaskRasterizerTests {
    @Test("outward handles bulge the polygon edge")
    func bulge() throws {
        let straight = try [
            MaskPoint(x: 0.2, y: 0.2),
            MaskPoint(x: 0.8, y: 0.2),
            MaskPoint(x: 0.8, y: 0.8),
            MaskPoint(x: 0.2, y: 0.8)
        ]
        let curved = try [
            MaskPoint(
                x: 0.2,
                y: 0.2,
                outHandle: MaskHandle(dx: 0, dy: -0.2)
            ),
            MaskPoint(
                x: 0.8,
                y: 0.2,
                inHandle: MaskHandle(dx: 0, dy: -0.2)
            ),
            MaskPoint(x: 0.8, y: 0.8),
            MaskPoint(x: 0.2, y: 0.8)
        ]
        let sharp = try #require(
            MaskRasterizer.coverage(
                masks: [ClipMask(points: straight)],
                size: 64
            )
        )
        let smooth = try #require(
            MaskRasterizer.coverage(
                masks: [ClipMask(points: curved)],
                size: 64
            )
        )
        #expect(sharp.value(column: 32, row: 8) == 0)
        #expect(smooth.value(column: 32, row: 8) > 0.5)
    }
}
