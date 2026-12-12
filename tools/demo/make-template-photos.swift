import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Generates vertical "camera sample" photos for the template demo.
/// Run with `swift tools/demo/make-template-photos.swift <dir>`.

struct PhotoStyle {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
    let label: String
}

let output = URL(
    fileURLWithPath: CommandLine.arguments.count > 1
        ? CommandLine.arguments[1]
        : "tools/.cache/p4-photos"
)
try FileManager.default.createDirectory(
    at: output,
    withIntermediateDirectories: true
)

let styles = [
    PhotoStyle(red: 0.12, green: 0.35, blue: 0.82, label: "蓝色样张"),
    PhotoStyle(red: 0.90, green: 0.42, blue: 0.12, label: "橙色样张"),
    PhotoStyle(red: 0.16, green: 0.62, blue: 0.38, label: "绿色样张"),
    PhotoStyle(red: 0.92, green: 0.78, blue: 0.10, label: "黄色样张"),
    PhotoStyle(red: 0.48, green: 0.28, blue: 0.78, label: "紫色样张"),
    PhotoStyle(red: 0.82, green: 0.18, blue: 0.22, label: "红色样张")
]

for (index, style) in styles.enumerated() {
    let url = output.appendingPathComponent("sample-\(index + 1).png")
    try draw(style: style, index: index + 1, to: url)
    print("wrote \(url.lastPathComponent)")
}

func draw(style: PhotoStyle, index: Int, to url: URL) throws {
    let width = 1080
    let height = 1350
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }
    drawBackdrop(context: context, style: style)
    drawText(
        "\(index) / 6",
        size: 150,
        at: CGPoint(x: 80, y: 900),
        context: context
    )
    drawText(
        style.label,
        size: 72,
        at: CGPoint(x: 80, y: 110),
        context: context
    )
    try save(context: context, to: url)
}

func drawBackdrop(context: CGContext, style: PhotoStyle) {
    let width = CGFloat(context.width)
    let height = CGFloat(context.height)
    let colors = [
        CGColor(red: style.red, green: style.green, blue: style.blue, alpha: 1),
        CGColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1)
    ]
    guard let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors as CFArray,
        locations: [0, 1]
    ) else {
        return
    }
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: height),
        end: CGPoint(x: width, y: 0),
        options: []
    )
    context.setFillColor(
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.12)
    )
    for bar in 0..<5 {
        context.fill(CGRect(
            x: 90 + CGFloat(bar) * 190,
            y: 180,
            width: 34,
            height: height * 0.55
        ))
    }
    context.setFillColor(
        CGColor(red: 1, green: 1, blue: 1, alpha: 0.92)
    )
    context.fillEllipse(in: CGRect(
        x: width * 0.62,
        y: height * 0.62,
        width: 240,
        height: 240
    ))
}

func save(context: CGContext, to url: URL) throws {
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(
              url as CFURL,
              UTType.png.identifier as CFString,
              1,
              nil
          ) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown)
    }
}

func drawText(
    _ text: String,
    size: CGFloat,
    at point: CGPoint,
    context: CGContext
) {
    let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String):
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.95)
    ]
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: attributes)
    )
    context.textPosition = point
    CTLineDraw(line, context)
}
