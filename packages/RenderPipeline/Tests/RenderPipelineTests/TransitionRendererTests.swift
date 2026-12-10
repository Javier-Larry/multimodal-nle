import CoreVideo
import Metal
import Testing
@testable import RenderPipeline

@Suite("Metal transition renderer")
struct TransitionRendererTests {
    @Test("a cross dissolve mixes two frames")
    func dissolves() throws {
        let renderer = try MetalFrameRenderer()
        let from = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let toBuffer = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 255, green: 0, red: 0, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            draws: [
                .transition(
                    MetalTransitionFrame(
                        fromBuffer: from,
                        toBuffer: toBuffer,
                        fromPreferredTransform: .identity,
                        toPreferredTransform: .identity,
                        kind: .crossDissolve,
                        progress: 0.5
                    )
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 4, row: 4),
            red: 128,
            green: 0,
            blue: 127,
            tolerance: 8
        )
    }

    @Test("a wipe reveals the incoming frame from the left")
    func wipes() throws {
        let renderer = try MetalFrameRenderer()
        let from = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let toBuffer = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 255, green: 0, red: 0, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            draws: [
                .transition(
                    MetalTransitionFrame(
                        fromBuffer: from,
                        toBuffer: toBuffer,
                        fromPreferredTransform: .identity,
                        toPreferredTransform: .identity,
                        kind: .wipe,
                        progress: 0.5
                    )
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 1, row: 4),
            red: 0,
            green: 0,
            blue: 255
        )
        expectColor(
            try pixel(in: destination, column: 6, row: 4),
            red: 255,
            green: 0,
            blue: 0
        )
    }

    @Test("a slide moves the incoming frame in from the right")
    func slides() throws {
        let renderer = try MetalFrameRenderer()
        let from = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let toBuffer = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 255, green: 0, red: 0, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            draws: [
                .transition(
                    MetalTransitionFrame(
                        fromBuffer: from,
                        toBuffer: toBuffer,
                        fromPreferredTransform: .identity,
                        toPreferredTransform: .identity,
                        kind: .slide,
                        progress: 0.5
                    )
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 1, row: 4),
            red: 255,
            green: 0,
            blue: 0
        )
        expectColor(
            try pixel(in: destination, column: 6, row: 4),
            red: 0,
            green: 0,
            blue: 255
        )
    }
}
