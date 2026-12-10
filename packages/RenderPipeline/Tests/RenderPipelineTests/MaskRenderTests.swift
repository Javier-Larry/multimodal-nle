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
