import CoreGraphics
import CoreText
import Foundation
import TimelineCore

public enum RichTextVerticalAlignment: String, Hashable, Sendable, Codable, CaseIterable {
    case top
    case center
    case bottom
}

/// Extended typography options used by `RichTextRenderer`. `ClipText` carries
/// the same persisted fields; this type adds render-time layout controls such
/// as safe-area width and height fractions.
public struct RichTextStyle: Equatable, Sendable {
    public var fontName: String?
    /// Fraction of the render height (0.02…0.4).
    public var fontSize: Double = 0.1
    public var color: ClipColorRGB = .white
    /// Optional second color; when set, glyphs are filled with a vertical gradient.
    public var gradientEndColor: ClipColorRGB?
    public var alignment: ClipTextAlignment = .center
    public var verticalAlignment: RichTextVerticalAlignment = .center
    /// Fraction of the font size, matching CoreText's percentage stroke width.
    public var strokeWidth: Double = 0
    public var strokeColor: ClipColorRGB = .black
    public var backgroundColor: ClipColorRGB?
    public var backgroundOpacity: Double = 0.6
    /// Corner radius and padding are fractions of the resolved font size.
    public var backgroundCornerRadius: Double = 0.25
    public var backgroundPadding: Double = 0.3
    public var shadowColor: ClipColorRGB = .black
    public var shadowOpacity: Double = 0
    public var shadowBlur: Double = 0.08
    public var shadowOffsetX: Double = 0
    public var shadowOffsetY: Double = -0.04
    public var lineSpacing: Double = 0.06
    public var kerning: Double = 0
    public var maxWidthFraction: Double = 0.9
    public var maxHeightFraction: Double = 0.86

    public init() {}

    public init(_ text: ClipText) {
        fontName = text.fontName
        fontSize = text.fontSize
        color = text.color
        alignment = text.alignment
        strokeWidth = text.strokeWidth
        strokeColor = text.strokeColor
        backgroundColor = text.backgroundColor
        backgroundOpacity = text.backgroundOpacity
        gradientEndColor = text.gradientEndColor
        verticalAlignment = RichTextVerticalAlignment(
            rawValue: text.verticalAlignment.rawValue
        ) ?? .center
        backgroundCornerRadius = text.backgroundCornerRadius
        backgroundPadding = text.backgroundPadding
        shadowColor = text.shadowColor
        shadowOpacity = text.shadowOpacity
        shadowBlur = text.shadowBlur
        shadowOffsetX = text.shadowOffsetX
        shadowOffsetY = text.shadowOffsetY
        lineSpacing = text.lineSpacing
        kerning = text.kerning
        maxWidthFraction = text.maxWidthFraction ?? 0.9
        maxHeightFraction = text.maxHeightFraction ?? 0.86
    }
}

/// Multi-layer CoreText renderer: safe-area anchored layout, CJK/emoji font
/// fallback, word wrapping, stroke, gradient fill, rounded background and
/// drop shadow. Output is a transparent full-frame CGImage.
public enum RichTextRenderer { // swiftlint:disable:this type_body_length
    public static func image( // swiftlint:disable:this function_body_length
        text: String,
        style: RichTextStyle,
        size: CGSize
    ) -> CGImage? {
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        guard width > 0, height > 0, !text.isEmpty else { return nil }
        guard let context = makeContext(width: width, height: height) else {
            return nil
        }
        let canvas = CGSize(width: width, height: height)
        context.clear(CGRect(origin: .zero, size: canvas))
        let points = fontSize(style, canvas)
        let font = makeFont(style: style, fontSize: points)
        let fill = attributed(text: text, style: style, font: font, isStrokeOnly: false)
        let framesetter = CTFramesetterCreateWithAttributedString(fill)
        let maximum = CGSize(
            width: canvas.width * clamped(style.maxWidthFraction, 0.2...1),
            height: canvas.height * clamped(style.maxHeightFraction, 0.2...1)
        )
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil, maximum, nil
        )
        let frameSize = CGSize(
            width: min(max(ceil(suggested.width) + 2, 1), maximum.width),
            height: min(max(ceil(suggested.height) + 2, 1), maximum.height)
        )
        let rect = frameRect(style: style, frameSize: frameSize, canvas: canvas)
        drawBackground(context: context, style: style, rect: rect, fontSize: points, canvas: canvas)

        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(
            framesetter, CFRange(location: 0, length: 0), path, nil
        )
        if style.shadowOpacity > 0 {
            context.saveGState()
            applyShadow(context: context, style: style, fontSize: points)
            if style.gradientEndColor != nil {
                if let layer = gradientLayer(text: text, style: style, font: font, frame: frame, canvas: canvas) {
                    context.draw(layer, in: CGRect(origin: .zero, size: canvas))
                }
            } else {
                drawFill(frame: frame, context: context)
            }
            context.restoreGState()
        }
        if style.strokeWidth > 0 {
            let stroke = attributed(text: text, style: style, font: font, isStrokeOnly: true)
            let strokeSetter = CTFramesetterCreateWithAttributedString(stroke)
            let strokeFrame = CTFramesetterCreateFrame(
                strokeSetter, CFRange(location: 0, length: 0), path, nil
            )
            drawFill(frame: strokeFrame, context: context)
        }
        if style.gradientEndColor != nil {
            if let layer = gradientLayer(text: text, style: style, font: font, frame: frame, canvas: canvas) {
                context.draw(layer, in: CGRect(origin: .zero, size: canvas))
            }
        } else {
            drawFill(frame: frame, context: context)
        }
        return context.makeImage()
    }

    private static func fontSize(_ style: RichTextStyle, _ canvas: CGSize) -> CGFloat {
        CGFloat(clamped(style.fontSize, 0.02...0.5)) * canvas.height
    }

    private static func clamped(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        min(max(value.isFinite ? value : range.lowerBound, range.lowerBound), range.upperBound)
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

    /// Adds a CJK/emoji cascade so a Latin-only font name still renders Chinese.
    private static func makeFont(style: RichTextStyle, fontSize: CGFloat) -> CTFont {
        let name = (style.fontName?.isEmpty == false ? style.fontName : nil) ?? "Helvetica"
        let base = CTFontCreateWithName(name as CFString, fontSize, nil)
        let descriptors = ["PingFang SC", "Hiragino Sans GB", "Apple Color Emoji"].map {
            CTFontDescriptorCreateWithNameAndSize($0 as CFString, fontSize)
        }
        let attributes: [CFString: Any] = [
            kCTFontCascadeListAttribute: descriptors
        ]
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base),
            attributes as CFDictionary
        )
        return CTFontCreateCopyWithAttributes(base, fontSize, nil, descriptor)
    }

    private static func attributed(
        text: String,
        style: RichTextStyle,
        font: CTFont,
        isStrokeOnly: Bool
    ) -> NSAttributedString {
        var ctAlignment = alignment(style.alignment)
        var lineSpacing = CGFloat(clamped(style.lineSpacing, -0.5...2)) * CTFontGetSize(font)
        var lineBreak = CTLineBreakMode.byWordWrapping
        let paragraph: CTParagraphStyle? = withUnsafePointer(to: &ctAlignment) { alignmentPointer in
            withUnsafePointer(to: &lineBreak) { breakPointer in
                withUnsafePointer(to: &lineSpacing) { spacingPointer in
                    let settings = [
                        CTParagraphStyleSetting(
                            spec: .alignment,
                            valueSize: MemoryLayout<CTTextAlignment>.size,
                            value: UnsafeRawPointer(alignmentPointer)
                        ),
                        CTParagraphStyleSetting(
                            spec: .lineBreakMode,
                            valueSize: MemoryLayout<CTLineBreakMode>.size,
                            value: UnsafeRawPointer(breakPointer)
                        ),
                        CTParagraphStyleSetting(
                            spec: .lineSpacingAdjustment,
                            valueSize: MemoryLayout<CGFloat>.size,
                            value: UnsafeRawPointer(spacingPointer)
                        )
                    ]
                    return CTParagraphStyleCreate(settings, settings.count)
                }
            }
        }
        guard let paragraph else {
            return NSAttributedString(string: text)
        }
        let foreground = isStrokeOnly
            ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0)
            : cgColor(style.color)
        let width = isStrokeOnly ? CGFloat(clamped(style.strokeWidth, 0...0.2)) * 100 : 0
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): foreground,
            NSAttributedString.Key(kCTStrokeColorAttributeName as String): cgColor(style.strokeColor),
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String): width,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(style.kerning) * CTFontGetSize(font)
        ]
        if !isStrokeOnly {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = 0
        }
        return NSAttributedString(string: text, attributes: attributes)
    }

    private static func frameRect(
        style: RichTextStyle,
        frameSize: CGSize,
        canvas: CGSize
    ) -> CGRect {
        let insetX = canvas.width * (1 - CGFloat(clamped(style.maxWidthFraction, 0.2...1))) / 2
        let insetY = canvas.height * (1 - CGFloat(clamped(style.maxHeightFraction, 0.2...1))) / 2
        var drawX = (canvas.width - frameSize.width) / 2
        switch style.alignment {
        case .left: drawX = insetX
        case .center: break
        case .right: drawX = canvas.width - insetX - frameSize.width
        }
        var drawY = (canvas.height - frameSize.height) / 2
        switch style.verticalAlignment {
        case .top: drawY = canvas.height - insetY - frameSize.height
        case .center: break
        case .bottom: drawY = insetY
        }
        return CGRect(
            x: max(0, min(drawX, canvas.width - frameSize.width)),
            y: max(0, min(drawY, canvas.height - frameSize.height)),
            width: frameSize.width,
            height: frameSize.height
        )
    }

    private static func drawBackground(
        context: CGContext,
        style: RichTextStyle,
        rect: CGRect,
        fontSize: CGFloat,
        canvas: CGSize
    ) {
        guard let background = style.backgroundColor else { return }
        let padding = CGFloat(clamped(style.backgroundPadding, 0...1)) * fontSize
        var rect = rect.insetBy(dx: -padding, dy: -padding * 0.55)
        rect = rect.intersection(CGRect(origin: .zero, size: canvas))
        guard !rect.isNull, !rect.isEmpty else { return }
        let radius = min(
            CGFloat(clamped(style.backgroundCornerRadius, 0...2)) * fontSize,
            min(rect.width, rect.height) / 2
        )
        let path = CGPath(
            roundedRect: rect,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )
        context.addPath(path)
        context.setFillColor(
            cgColor(background, alpha: clamped(style.backgroundOpacity, 0...1))
        )
        context.fillPath()
    }

    private static func applyShadow(
        context: CGContext,
        style: RichTextStyle,
        fontSize: CGFloat
    ) {
        let shadow = CGColor(
            srgbRed: style.shadowColor.red,
            green: style.shadowColor.green,
            blue: style.shadowColor.blue,
            alpha: clamped(style.shadowOpacity, 0...1)
        )
        let offset = CGSize(
            width: CGFloat(style.shadowOffsetX) * fontSize,
            height: CGFloat(style.shadowOffsetY) * fontSize
        )
        let blur = CGFloat(clamped(style.shadowBlur, 0...1)) * fontSize
        context.setShadow(offset: offset, blur: blur, color: shadow)
    }

    private static func drawFill(frame: CTFrame, context: CGContext) {
        context.saveGState()
        context.textMatrix = .identity
        CTFrameDraw(frame, context)
        context.restoreGState()
    }

    /// Renders glyphs in white into a transparent layer, fills a vertical
    /// gradient, then keeps only the glyph silhouette with `destinationIn`.
    private static func gradientLayer(
        text: String,
        style: RichTextStyle,
        font: CTFont,
        frame: CTFrame,
        canvas: CGSize
    ) -> CGImage? {
        let width = Int(canvas.width)
        let height = Int(canvas.height)
        guard let layer = makeContext(width: width, height: height) else { return nil }
        var maskStyle = style
        maskStyle.color = .white
        let maskAttributed = attributed(text: text, style: maskStyle, font: font, isStrokeOnly: false)
        let maskSetter = CTFramesetterCreateWithAttributedString(maskAttributed)
        let framePath = CTFrameGetPath(frame)
        let maskFrame = CTFramesetterCreateFrame(
            maskSetter, CFRange(location: 0, length: 0), framePath, nil
        )
        layer.clear(CGRect(origin: .zero, size: canvas))
        layer.saveGState()
        layer.textMatrix = .identity
        CTFrameDraw(maskFrame, layer)
        layer.restoreGState()

        let colors = [
            cgColor(style.color), cgColor(style.gradientEndColor ?? style.color)
        ] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]
        ) else { return nil }
        let bounds = framePath.boundingBoxOfPath
        let start = CGPoint(x: bounds.minX, y: bounds.maxY)
        let end = CGPoint(x: bounds.minX, y: bounds.minY)
        guard let gradientContext = makeContext(width: width, height: height) else { return nil }
        gradientContext.drawLinearGradient(gradient, start: start, end: end, options: [])
        gradientContext.setBlendMode(.destinationIn)
        guard let maskImage = layer.makeImage() else { return nil }
        gradientContext.draw(maskImage, in: CGRect(origin: .zero, size: canvas))
        return gradientContext.makeImage()
    }

    private static func cgColor(_ color: ClipColorRGB, alpha: Double = 1) -> CGColor {
        CGColor(
            srgbRed: color.red, green: color.green, blue: color.blue,
            alpha: CGFloat(max(0, min(1, alpha)))
        )
    }

    private static func alignment(_ alignment: ClipTextAlignment) -> CTTextAlignment {
        switch alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        }
    }
}
