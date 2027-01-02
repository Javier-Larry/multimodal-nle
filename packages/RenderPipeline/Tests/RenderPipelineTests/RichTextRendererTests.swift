import CoreGraphics
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private struct TextPixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init(_ image: CGImage) {
        width = image.width
        height = image.height
        let data = image.dataProvider?.data as Data? ?? Data()
        bytes = Array(data)
    }

    func alpha(pixelX: Int, pixelY: Int) -> UInt8 {
        bytes[pixelY * width * 4 + pixelX * 4 + 3]
    }

    func red(pixelX: Int, pixelY: Int) -> UInt8 {
        bytes[pixelY * width * 4 + pixelX * 4]
    }

    func green(pixelX: Int, pixelY: Int) -> UInt8 {
        bytes[pixelY * width * 4 + pixelX * 4 + 1]
    }

    func blue(pixelX: Int, pixelY: Int) -> UInt8 {
        bytes[pixelY * width * 4 + pixelX * 4 + 2]
    }

    var alphaCount: Int {
        var count = 0
        for index in stride(from: 3, to: bytes.count, by: 4) where bytes[index] > 0 {
            count += 1
        }
        return count
    }

    // swiftlint:disable:next large_tuple
    var alphaBounds: (minX: Int, maxX: Int, minY: Int, maxY: Int)? {
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        for pixelY in 0..<height {
            for pixelX in 0..<width where alpha(pixelX: pixelX, pixelY: pixelY) > 8 {
                minX = min(minX, pixelX)
                maxX = max(maxX, pixelX)
                minY = min(minY, pixelY)
                maxY = max(maxY, pixelY)
            }
        }
        guard maxX >= 0 else { return nil }
        return (minX, maxX, minY, maxY)
    }

    func alphaCentroidY(minY: Int, maxY: Int) -> Double {
        var weighted = 0.0
        var weight = 0.0
        for pixelY in minY...maxY {
            for pixelX in 0..<width {
                let value = Int(alpha(pixelX: pixelX, pixelY: pixelY))
                weighted += Double(pixelY) * Double(value)
                weight += Double(value)
            }
        }
        return weight > 0 ? weighted / weight : 0
    }

    func alphaCentroidX(minY: Int, maxY: Int) -> Double {
        var weighted = 0.0
        var weight = 0.0
        for pixelY in minY...maxY {
            for pixelX in 0..<width {
                let value = Int(alpha(pixelX: pixelX, pixelY: pixelY))
                weighted += Double(pixelX) * Double(value)
                weight += Double(value)
            }
        }
        return weight > 0 ? weighted / weight : 0
    }
}

@Suite("Rich text renderer")
struct RichTextRendererTests { // swiftlint:disable:this type_body_length
    private let canvas = CGSize(width: 480, height: 270)

    @Test("ClipText style mapping preserves the base fields")
    func styleMapping() throws {
        let gradient = try ClipColorRGB(red: 1, green: 0.2, blue: 0.1)
        let shadow = try ClipColorRGB(red: 0, green: 0.4, blue: 0.8)
        let text = try ClipText(
            content: "字幕", fontName: "PingFang SC", fontSize: 0.08,
            color: try ClipColorRGB(red: 1, green: 0.9, blue: 0.2),
            alignment: .left, strokeWidth: 0.03, strokeColor: .black,
            backgroundColor: .black, backgroundOpacity: 0.4,
            gradientEndColor: gradient, verticalAlignment: .top,
            backgroundCornerRadius: 1.1, backgroundPadding: 0.9,
            shadowColor: shadow, shadowOpacity: 0.7, shadowBlur: 0.3,
            shadowOffsetX: 0.12, shadowOffsetY: 0.2,
            lineSpacing: 0.25, kerning: 0.4,
            maxWidthFraction: 0.7, maxHeightFraction: 0.5
        )
        let style = RichTextStyle(text)
        #expect(style.fontName == "PingFang SC")
        #expect(style.fontSize == 0.08)
        #expect(style.alignment == .left)
        #expect(style.strokeWidth == 0.03)
        #expect(style.backgroundOpacity == 0.4)
        #expect(style.gradientEndColor == gradient)
        #expect(style.verticalAlignment == .top)
        #expect(style.backgroundCornerRadius == 1.1)
        #expect(style.backgroundPadding == 0.9)
        #expect(style.shadowColor == shadow)
        #expect(style.shadowOpacity == 0.7)
        #expect(style.shadowBlur == 0.3)
        #expect(style.shadowOffsetX == 0.12)
        #expect(style.shadowOffsetY == 0.2)
        #expect(style.lineSpacing == 0.25)
        #expect(style.kerning == 0.4)
        #expect(style.maxWidthFraction == 0.7)
        #expect(style.maxHeightFraction == 0.5)
    }

    @Test("ClipText without max fractions keeps the renderer defaults")
    func styleMappingDefaultFractions() throws {
        let style = RichTextStyle(try ClipText(content: "字幕"))
        #expect(style.maxWidthFraction == 0.9)
        #expect(style.maxHeightFraction == 0.86)
    }

    @Test("rasterizer renders ClipText with gradient, shadow and top anchor")
    func rasterizerUsesRichText() throws {
        let text = try ClipText(
            content: "霓虹\n标题",
            fontSize: 0.2,
            color: try ClipColorRGB(red: 0, green: 0.8, blue: 1),
            backgroundColor: .black,
            backgroundOpacity: 0.5,
            gradientEndColor: try ClipColorRGB(red: 1, green: 0, blue: 0.6),
            verticalAlignment: .top,
            backgroundCornerRadius: 0.8,
            backgroundPadding: 0.5,
            shadowColor: .black,
            shadowOpacity: 0.8,
            shadowBlur: 0.2,
            shadowOffsetX: 0.1,
            shadowOffsetY: -0.1,
            lineSpacing: 0.2,
            kerning: 0.1
        )
        let image = try #require(
            TextRasterizer.image(text: text, size: CGSize(width: 640, height: 360))
        )
        #expect(image.width == 640)
        #expect(image.height == 360)
        let pixels = TextPixels(image)
        #expect(pixels.alphaCount > 2000)
        let bounds = try #require(pixels.alphaBounds)
        // CoreGraphics emits bottom-up rows, so top anchoring sits in high rows.
        #expect(bounds.maxY > image.height * 2 / 3)
    }

    @Test("Chinese glyphs render through fallback with a Latin font name")
    func cjkFallback() throws {
        var style = RichTextStyle()
        style.fontSize = 0.25
        style.fontName = "Helvetica"
        let image = try #require(
            RichTextRenderer.image(text: "海洋之心", style: style, size: canvas)
        )
        let pixels = TextPixels(image)
        #expect(pixels.alphaCount > 1500)
        #expect(pixels.alphaBounds != nil)
    }

    @Test("vertical anchor moves text between top, center and bottom")
    func verticalAnchors() throws {
        var top = RichTextStyle()
        top.fontSize = 0.2
        top.verticalAlignment = .top
        var center = top
        center.verticalAlignment = .center
        var bottom = top
        bottom.verticalAlignment = .bottom
        let topPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: top, size: canvas))
        )
        let centerPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: center, size: canvas))
        )
        let bottomPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: bottom, size: canvas))
        )
        let topY = topPixels.alphaCentroidY(minY: 0, maxY: Int(canvas.height) - 1)
        let centerY = centerPixels.alphaCentroidY(minY: 0, maxY: Int(canvas.height) - 1)
        let bottomY = bottomPixels.alphaCentroidY(minY: 0, maxY: Int(canvas.height) - 1)
        #expect(topY < centerY)
        #expect(centerY < bottomY)
        #expect(centerY > 100 && centerY < 170)
    }

    @Test("left, center and right alignment differ for ragged lines")
    func alignment() throws {
        var left = RichTextStyle()
        left.fontSize = 0.12
        left.alignment = .left
        var center = left
        center.alignment = .center
        var right = left
        right.alignment = .right
        let text = "短\n长长长长长长长长"
        let leftPixels = TextPixels(
            try #require(RichTextRenderer.image(text: text, style: left, size: canvas))
        )
        let centerPixels = TextPixels(
            try #require(RichTextRenderer.image(text: text, style: center, size: canvas))
        )
        let rightPixels = TextPixels(
            try #require(RichTextRenderer.image(text: text, style: right, size: canvas))
        )
        // Only the first line (short line) sits in the upper half of the block.
        let firstLineMaxY = min(
            leftPixels.alphaBounds?.minY ?? 0,
            centerPixels.alphaBounds?.minY ?? 0
        ) + 70
        let firstLineMinY = min(
            leftPixels.alphaBounds?.minY ?? 0,
            centerPixels.alphaBounds?.minY ?? 0
        )
        let leftX = leftPixels.alphaCentroidX(minY: firstLineMinY, maxY: firstLineMaxY)
        let centerX = centerPixels.alphaCentroidX(minY: firstLineMinY, maxY: firstLineMaxY)
        let rightX = rightPixels.alphaCentroidX(minY: firstLineMinY, maxY: firstLineMaxY)
        #expect(leftX < centerX)
        #expect(rightX > centerX + 40)
    }

    @Test("stroke adds dark outline pixels around white glyphs")
    func stroke() throws {
        var plain = RichTextStyle()
        plain.fontSize = 0.3
        plain.color = .white
        var outlined = plain
        outlined.strokeWidth = 0.1
        outlined.strokeColor = .black
        let plainPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: plain, size: canvas))
        )
        let outlinePixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: outlined, size: canvas))
        )
        var dark = 0
        for pixelY in 0..<outlinePixels.height {
            for pixelX in 0..<outlinePixels.width {
                let alpha = outlinePixels.alpha(pixelX: pixelX, pixelY: pixelY)
                let red = Int(outlinePixels.red(pixelX: pixelX, pixelY: pixelY))
                if alpha > 120 && red < 50 { dark += 1 }
            }
        }
        #expect(dark > 100)
        #expect(outlinePixels.alphaCount > plainPixels.alphaCount)
    }

    @Test("shadow paints soft alpha outside the glyph silhouette")
    func shadow() throws {
        var plain = RichTextStyle()
        plain.fontSize = 0.25
        plain.color = .white
        plain.backgroundColor = nil
        var shadowed = plain
        shadowed.shadowOpacity = 0.8
        shadowed.shadowBlur = 0.18
        shadowed.shadowOffsetX = 0.15
        shadowed.shadowOffsetY = -0.15
        let plainPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: plain, size: canvas))
        )
        let shadowPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: shadowed, size: canvas))
        )
        var soft = 0
        for pixelY in 0..<shadowPixels.height {
            for pixelX in 0..<shadowPixels.width {
                let alpha = shadowPixels.alpha(pixelX: pixelX, pixelY: pixelY)
                if alpha > 2 && alpha < 140 { soft += 1 }
            }
        }
        #expect(soft > 100)
        #expect(shadowPixels.alphaCount > plainPixels.alphaCount + 100)
    }

    @Test("background is a rounded pill with transparent corners")
    func roundedBackground() throws {
        var style = RichTextStyle()
        style.fontSize = 0.18
        style.backgroundColor = .black
        style.backgroundOpacity = 1
        style.backgroundCornerRadius = 0.6
        style.backgroundPadding = 0.45
        let pixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: style, size: canvas))
        )
        let bounds = try #require(pixels.alphaBounds)
        #expect(pixels.alpha(pixelX: bounds.minX, pixelY: bounds.minY) < 10)
        #expect(pixels.alpha(pixelX: bounds.maxX, pixelY: bounds.minY) < 10)
        #expect(pixels.alpha(pixelX: bounds.minX, pixelY: bounds.maxY) < 10)
        let midX = (bounds.minX + bounds.maxX) / 2
        #expect(pixels.alpha(pixelX: midX, pixelY: bounds.minY + 3) > 200)
        #expect(pixels.red(pixelX: midX, pixelY: bounds.minY + 3) < 10)
    }

    @Test("gradient fill runs from the start color at the top to the end color")
    func gradient() throws {
        var style = RichTextStyle()
        style.fontSize = 0.32
        style.fontName = "Helvetica"
        style.color = try ClipColorRGB(red: 1, green: 0, blue: 0)
        style.gradientEndColor = try ClipColorRGB(red: 0, green: 0, blue: 1)
        let pixels = TextPixels(
            try #require(RichTextRenderer.image(text: "H", style: style, size: canvas))
        )
        let bounds = try #require(pixels.alphaBounds)
        var topRed = 0
        var bottomBlue = 0
        var opaque = 0
        for pixelY in bounds.minY...bounds.maxY {
            for pixelX in 0..<pixels.width where pixels.alpha(pixelX: pixelX, pixelY: pixelY) > 200 {
                opaque += 1
                let red = Int(pixels.red(pixelX: pixelX, pixelY: pixelY))
                let blue = Int(pixels.blue(pixelX: pixelX, pixelY: pixelY))
                if pixelY < bounds.minY + 40 && red > blue { topRed += 1 }
                if pixelY > bounds.maxY - 40 && blue > red { bottomBlue += 1 }
            }
        }
        #expect(opaque > 500)
        #expect(topRed > 50)
        #expect(bottomBlue > 50)
    }

    @Test("long text wraps into multiple lines inside the safe width")
    func wrapping() throws {
        var style = RichTextStyle()
        style.fontSize = 0.12
        let shortPixels = TextPixels(
            try #require(RichTextRenderer.image(text: "海", style: style, size: canvas))
        )
        let longPixels = TextPixels(
            try #require(
                RichTextRenderer.image(
                    text: String(repeating: "海洋之风", count: 12),
                    style: style, size: canvas
                )
            )
        )
        let shortHeight = (shortPixels.alphaBounds?.maxY ?? 0) - (shortPixels.alphaBounds?.minY ?? 0)
        let longHeight = (longPixels.alphaBounds?.maxY ?? 0) - (longPixels.alphaBounds?.minY ?? 0)
        #expect(longHeight > shortHeight * 2)
        let bounds = try #require(longPixels.alphaBounds)
        #expect(bounds.minX > 0 && bounds.maxX < Int(canvas.width) - 1)
    }

    @Test("empty text produces no image")
    func empty() {
        #expect(RichTextRenderer.image(text: "", style: RichTextStyle(), size: canvas) == nil)
    }
}
