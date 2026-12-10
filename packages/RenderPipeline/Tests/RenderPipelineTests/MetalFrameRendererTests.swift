import CoreVideo
import Metal
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Metal frame renderer")
struct MetalFrameRendererTests {
    @Test("an identity layer fills the frame")
    func identityFillsFrame() throws {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 4, row: 4),
            red: 255,
            green: 0,
            blue: 0
        )
        expectColor(
            try pixel(in: destination, column: 0, row: 0),
            red: 255,
            green: 0,
            blue: 0
        )
    }

    @Test("scale and position leave the surrounding frame black")
    func scaleLeavesBackground() throws {
        let renderer = try MetalFrameRenderer()
        let source = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: source,
                    transform: ClipTransform(scale: 0.5),
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal
                )
            ],
            to: destination
        )

        expectColor(
            try pixel(in: destination, column: 4, row: 4),
            red: 255,
            green: 0,
            blue: 0
        )
        expectColor(
            try pixel(in: destination, column: 0, row: 0),
            red: 0,
            green: 0,
            blue: 0
        )
    }

    @Test("opacity blends the upper layer over the lower one")
    func opacityBlends() throws {
        let renderer = try MetalFrameRenderer()
        let blue = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 255, green: 0, red: 0, alpha: 255)
        )
        let red = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let destination = try makePixelBuffer(
            width: 8,
            height: 8,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )

        try renderer.render(
            layers: [
                MetalFrameLayer(
                    pixelBuffer: blue,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 1,
                    blendMode: .normal
                ),
                MetalFrameLayer(
                    pixelBuffer: red,
                    transform: .identity,
                    preferredTransform: .identity,
                    opacity: 0.5,
                    blendMode: .normal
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
}
