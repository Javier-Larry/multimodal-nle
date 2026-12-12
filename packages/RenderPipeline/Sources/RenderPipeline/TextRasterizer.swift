import CoreGraphics
import CoreText
import Foundation
import TimelineCore

/// Rasterizes editable text into a full-frame transparent CGImage. Transform
/// keyframes then move/scale/rotate it like any other layer.
enum TextRasterizer {
    static func image(text: ClipText, size: CGSize) -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        guard width > 0, height > 0 else { return nil }
        guard let context = makeContext(width: width, height: height) else {
            return nil
        }
        context.clear(CGRect(origin: .zero, size: size))

        let fontSize = CGFloat(text.fontSize) * size.height
        let font = CTFontCreateWithName(
            (text.fontName ?? "Helvetica") as CFString,
            fontSize,
            nil
        )
        let attributed = attributedString(
            text: text,
            font: font,
            fontSize: fontSize
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        let maximum = CGSize(width: size.width * 0.9, height: size.height * 0.9)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter,
            CFRange(location: 0, length: 0),
            nil,
            maximum,
            nil
        )
        let frameSize = CGSize(
            width: min(max(suggested.width + fontSize * 0.3, fontSize), maximum.width),
            height: min(suggested.height + fontSize * 0.2, maximum.height)
        )
        let rect = frameRect(text: text, frameSize: frameSize, canvas: size)
        drawBackground(
            context: context,
            text: text,
            rect: rect,
            fontSize: fontSize
        )
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(
            framesetter,
            CFRange(location: 0, length: 0),
            path,
            nil
        )
        CTFrameDraw(frame, context)
        return context.makeImage()
    }

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private static func attributedString(
        text: ClipText,
        font: CTFont,
        fontSize: CGFloat
    ) -> NSAttributedString {
        var ctAlignment = alignment(text.alignment)
        var lineBreak = CTLineBreakMode.byWordWrapping
        let settings = [
            CTParagraphStyleSetting(
                spec: .alignment,
                valueSize: MemoryLayout<CTTextAlignment>.size,
                value: &ctAlignment
            ),
            CTParagraphStyleSetting(
                spec: .lineBreakMode,
                valueSize: MemoryLayout<CTLineBreakMode>.size,
                value: &lineBreak
            )
        ]
        let paragraph = CTParagraphStyleCreate(settings, settings.count)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                cgColor(text.color),
            NSAttributedString.Key(kCTStrokeColorAttributeName as String):
                cgColor(text.strokeColor),
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String):
                -text.strokeWidth * 100,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String):
                paragraph
        ]
        return NSAttributedString(string: text.content, attributes: attributes)
    }

    private static func frameRect(
        text: ClipText,
        frameSize: CGSize,
        canvas: CGSize
    ) -> CGRect {
        var originX: CGFloat = (canvas.width - frameSize.width) / 2
        switch text.alignment {
        case .left:
            originX = canvas.width * 0.05
        case .right:
            originX = canvas.width * 0.95 - frameSize.width
        case .center:
            break
        }
        return CGRect(
            x: originX,
            y: (canvas.height - frameSize.height) / 2,
            width: frameSize.width,
            height: frameSize.height
        )
    }

    private static func drawBackground(
        context: CGContext,
        text: ClipText,
        rect: CGRect,
        fontSize: CGFloat
    ) {
        guard let background = text.backgroundColor else { return }
        context.setFillColor(
            cgColor(background).copy(alpha: text.backgroundOpacity)
                ?? cgColor(background)
        )
        context.fill(rect.insetBy(dx: -fontSize * 0.15, dy: -fontSize * 0.08))
    }

    private static func cgColor(_ color: ClipColorRGB) -> CGColor {
        CGColor(
            srgbRed: color.red,
            green: color.green,
            blue: color.blue,
            alpha: 1
        )
    }

    private static func alignment(_ alignment: ClipTextAlignment) -> CTTextAlignment {
        switch alignment {
        case .left:
            .left
        case .center:
            .center
        case .right:
            .right
        }
    }
}
