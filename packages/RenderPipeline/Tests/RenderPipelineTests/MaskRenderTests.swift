import CoreVideo
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func halfFrameMask(inverted: Bool = false) throws -> MaskCoverage {
    let mask = try ClipMask(
        points: [
            try MaskPoint(x: 0, y: 0),
            try MaskPoint(x: 0.5, y: 0),
            try MaskPoint(x: 0.5, y: 1),
            try MaskPoint(x: 0, y: 1)
        ],
        isInverted: inverted
    )
    return try #require(MaskRasterizer.coverage(masks: [mask], size: 64))
}

private func colorBuffer(_ color: BGRA, size: Int = 8) throws -> CVPixelBuffer {
    try makePixelBuffer(width: size, height: size, color: color)
}

@Suite("Mask and key compositing")
struct MaskRenderTests {
    @Test("a mask clips the layer alpha")
    func maskClips() throws {
        let renderer = try MetalFrameRenderer()
        let white = try colorBuffer(
            BGRA(blue: 255, green: 255, red: 255, alpha: 255)
        )
        let destination = try colorBuffer(BGRA(blue: 0, green: 0, red: 0, alpha: 255))

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: white,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    mask: try halfFrameMask()
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 1, row: 4),
            red: 255,
            green: 255,
            blue: 255
        )
        expectColor(
            try pixel(in: destination, column: 6, row: 4),
            red: 0,
            green: 0,
            blue: 0
        )
    }

    @Test("an inverted mask keeps the other half")
    func invertedMask() throws {
        let renderer = try MetalFrameRenderer()
        let white = try colorBuffer(
            BGRA(blue: 255, green: 255, red: 255, alpha: 255)
        )
        let destination = try colorBuffer(BGRA(blue: 0, green: 0, red: 0, alpha: 255))

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: white,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal,
                    mask: try halfFrameMask(inverted: true)
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 1, row: 4),
            red: 0,
            green: 0,
            blue: 0
        )
        expectColor(
            try pixel(in: destination, column: 6, row: 4),
            red: 255,
            green: 255,
            blue: 255
        )
    }

    @Test("a transition honors the key on the outgoing clip")
    func transitionKey() throws {
        let renderer = try MetalFrameRenderer()
        let green = try colorBuffer(
            BGRA(blue: 20, green: 220, red: 10, alpha: 255),
            size: 4
        )
        let red = try colorBuffer(
            BGRA(blue: 0, green: 0, red: 255, alpha: 255),
            size: 4
        )
        let destination = try colorBuffer(BGRA(blue: 0, green: 0, red: 0, alpha: 255))
        let background = try colorBuffer(
            BGRA(blue: 200, green: 30, red: 30, alpha: 255)
        )

        try renderer.render(
            draws: [
                .video(
                    MetalFrameLayer(
                        pixelBuffer: background,
                        transform: .identity,
                        preferredTransform: .identity,
                        opacity: 1,
                        blendMode: .normal
                    )
                ),
                .transition(
                    MetalTransitionFrame(
                        fromBuffer: green,
                        toBuffer: red,
                        fromPreferredTransform: .identity,
                        toPreferredTransform: .identity,
                        fromChromaKey: try ClipChromaKey(
                            keyColor: .green,
                            tolerance: 0.25,
                            softness: 0.1,
                            spill: 0.8
                        ),
                        kind: .crossDissolve,
                        progress: 0
                    )
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 4, row: 4),
            red: 30,
            green: 30,
            blue: 200
        )
    }
}

@Suite("Animated mask coverage")
struct AnimatedMaskCoverageTests {
    private func square(_ offset: Double) throws -> [MaskPoint] {
        [
            try MaskPoint(x: offset, y: 0.2),
            try MaskPoint(x: offset + 0.3, y: 0.2),
            try MaskPoint(x: offset + 0.3, y: 0.8),
            try MaskPoint(x: offset, y: 0.8)
        ]
    }

    @Test("rasterizer samples the polygon at the requested clip time")
    func evaluatesKeyframes() throws {
        let mask = try ClipMask(
            points: try square(0),
            keyframes: [
                try MaskKeyframe(time: .zero, points: try square(0)),
                try MaskKeyframe(
                    time: try RationalTime(num: 2, den: 1),
                    points: try square(0.5)
                )
            ]
        )
        let duration = try RationalTime(num: 2, den: 1)
        let start = try #require(
            MaskRasterizer.coverage(masks: [mask], size: 64, at: .zero, duration: duration)
        )
        let end = try #require(
            MaskRasterizer.coverage(
                masks: [mask],
                size: 64,
                at: try RationalTime(num: 2, den: 1),
                duration: duration
            )
        )
        // Column 10 (x ~0.16) is inside the left square, column 50 (x ~0.8)
        // is inside the right square.
        #expect(start.value(column: 10, row: 32) > 0.9)
        #expect(start.value(column: 50, row: 32) < 0.1)
        #expect(end.value(column: 10, row: 32) < 0.1)
        #expect(end.value(column: 50, row: 32) > 0.9)
    }
}
