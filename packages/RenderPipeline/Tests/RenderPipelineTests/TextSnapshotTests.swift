import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import TimelineCore
@testable import RenderPipeline

@Suite("Text snapshot")
struct TextSnapshotTests {
    @Test("text rasterizes upright")
    func textImage() throws {
        let text = try ClipText(
            content: "Hello 你好\n第二行",
            fontSize: 0.13,
            color: .white,
            alignment: .center,
            backgroundColor: .black,
            backgroundOpacity: 0.5
        )
        let image = try #require(
            TextRasterizer.image(text: text, size: CGSize(width: 640, height: 360))
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-text-raster.png")
        let destination = try #require(
            CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        )
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        print("text raster: \(url.path)")
    }
}
