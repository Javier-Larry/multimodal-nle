// swiftlint:disable file_length function_body_length function_parameter_count identifier_name type_body_length
import AVFoundation
import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import TimelineCore

public enum SupplementalClipKind: String, CaseIterable, Codable, Hashable, Sendable {
    case titleCard
    case gradientLoop
    case countdown
    case quoteCard
    case accentSweep
}

public struct ClipColorRGBA: Codable, Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let midnight = ClipColorRGBA(red: 0.06, green: 0.09, blue: 0.18)
    public static let indigo = ClipColorRGBA(red: 0.16, green: 0.2, blue: 0.45)
    public static let sun = ClipColorRGBA(red: 1, green: 0.72, blue: 0.25)
    public static let coral = ClipColorRGBA(red: 1, green: 0.35, blue: 0.3)
    public static let mint = ClipColorRGBA(red: 0.3, green: 0.9, blue: 0.75)
    public static let white = ClipColorRGBA(red: 1, green: 1, blue: 1)

    var cgColor: CGColor {
        CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

public enum SupplementalClipError: Error, Equatable, Sendable {
    case invalidSpec
    case cannotWrite
    case writerFailed
}

/// A deterministic, code-drawn video clip. These are real media files that
/// can be imported as ordinary assets, so they work with every existing
/// timeline/export/agent path without a special clip source kind.
public struct SupplementalClipSpec: Codable, Hashable, Sendable {
    public let kind: SupplementalClipKind
    public let title: String
    public let subtitle: String?
    public let duration: RationalTime
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime
    public let primary: ClipColorRGBA
    public let secondary: ClipColorRGBA
    public let accent: ClipColorRGBA
    public let seed: UInt64

    public init(
        kind: SupplementalClipKind,
        title: String,
        subtitle: String? = nil,
        duration: RationalTime,
        width: Int = 1280,
        height: Int = 720,
        frameRate: RationalTime = (try? RationalTime(num: 30, den: 1)) ?? .zero,
        primary: ClipColorRGBA = .midnight,
        secondary: ClipColorRGBA = .indigo,
        accent: ClipColorRGBA = .sun,
        seed: UInt64 = 1
    ) throws(SupplementalClipError) {
        guard duration > .zero,
              width >= 64, width <= 4096, height >= 64, height <= 4096,
              width % 2 == 0, height % 2 == 0,
              frameRate > .zero,
              title.count <= 80,
              (subtitle?.count ?? 0) <= 120
        else {
            throw .invalidSpec
        }
        let seconds = Double(duration.num) / Double(duration.den)
        guard seconds <= 120 else {
            throw .invalidSpec
        }
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.duration = duration
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.primary = primary
        self.secondary = secondary
        self.accent = accent
        self.seed = seed
    }

    public var frameCount: Int {
        let seconds = Double(duration.num) / Double(duration.den)
        let fps = Double(frameRate.num) / Double(frameRate.den)
        return max(1, Int((seconds * fps).rounded()))
    }

    public var secondsPerFrame: Double {
        Double(frameRate.den) / Double(frameRate.num)
    }
}

/// Draws one frame of a supplemental clip. Pure CoreGraphics/CoreText, so it
/// is deterministic for the same spec and frame index and testable without a
/// writer.
public enum SupplementalClipFrameRenderer {
    public static func draw(
        _ spec: SupplementalClipSpec,
        frame: Int,
        frameCount: Int,
        context: CGContext
    ) {
        let width = CGFloat(spec.width)
        let height = CGFloat(spec.height)
        let progress = frameCount > 1
            ? Double(frame) / Double(frameCount - 1)
            : 0
        drawBackground(spec, progress: progress, context: context, size: CGSize(width: width, height: height))
        switch spec.kind {
        case .gradientLoop:
            break
        case .titleCard:
            drawTitleCard(spec, progress: progress, context: context, size: CGSize(width: width, height: height))
        case .quoteCard:
            drawQuoteCard(spec, progress: progress, context: context, size: CGSize(width: width, height: height))
        case .countdown:
            drawCountdown(spec, frame: frame, frameCount: frameCount, context: context, size: CGSize(width: width, height: height))
        case .accentSweep:
            drawSweep(spec, progress: progress, context: context, size: CGSize(width: width, height: height))
        }
        drawVignette(context: context, size: CGSize(width: width, height: height))
    }

    private static func drawBackground(
        _ spec: SupplementalClipSpec,
        progress: Double,
        context: CGContext,
        size: CGSize
    ) {
        let colors = [spec.primary.cgColor, spec.secondary.cgColor] as CFArray
        let space = CGColorSpaceCreateDeviceRGB()
        guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) else {
            context.setFillColor(spec.primary.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            return
        }
        let angle = progress * 2 * Double.pi
        let dx = CGFloat(cos(angle)) * size.width * 0.35
        let dy = CGFloat(sin(angle)) * size.height * 0.35
        let start = CGPoint(x: size.width * 0.5 - dx, y: size.height * 0.5 - dy)
        let end = CGPoint(x: size.width * 0.5 + dx, y: size.height * 0.5 + dy)
        context.drawLinearGradient(
            gradient,
            start: start,
            end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        // Seeded drifting discs give supplied clips texture without any media.
        var rng = SeededRandom(seed: spec.seed)
        let discCount = 5
        for index in 0..<discCount {
            let baseX = Double(rng.next() % 1000) / 1000
            let baseY = Double(rng.next() % 1000) / 1000
            let radius = 0.08 + Double(rng.next() % 100) / 500
            let speed = 0.5 + Double(rng.next() % 100) / 100
            let phase = Double(index) * 1.7
            let driftX = sin(progress * 2 * Double.pi * speed + phase) * 0.08
            let driftY = cos(progress * 2 * Double.pi * speed + phase) * 0.06
            let center = CGPoint(
                x: (baseX + driftX) * size.width,
                y: (baseY + driftY) * size.height
            )
            let color = index % 2 == 0 ? spec.accent : ClipColorRGBA.white
            context.setFillColor(color.cgColor.copy(alpha: 0.07) ?? color.cgColor)
            context.fillEllipse(
                in: CGRect(
                    x: center.x - radius * size.width,
                    y: center.y - radius * size.width,
                    width: radius * size.width * 2,
                    height: radius * size.width * 2
                )
            )
        }
    }

    private static func drawVignette(context: CGContext, size: CGSize) {
        let colors = [
            CGColor(red: 0, green: 0, blue: 0, alpha: 0.34),
            CGColor(red: 0, green: 0, blue: 0, alpha: 0)
        ] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: [0, 1]
        ) else {
            return
        }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: min(size.width, size.height) * 0.25,
            endCenter: center,
            endRadius: max(size.width, size.height) * 0.72,
            options: [.drawsAfterEndLocation]
        )
    }

    private static func eased(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    private static func drawTitleCard(
        _ spec: SupplementalClipSpec,
        progress: Double,
        context: CGContext,
        size: CGSize
    ) {
        let intro = eased(progress / 0.18)
        let outro = eased((1 - progress) / 0.14)
        let alpha = min(intro, outro)
        let lift = CGFloat((1 - intro) * 18)
        let titleSize = min(size.height * 0.11, size.width / CGFloat(max(spec.title.count, 8)) * 1.35)
        let titleFont = font(named: "HelveticaNeue-Bold", size: max(titleSize, 28))
        let lines = wrap(spec.title, font: titleFont, maxWidth: size.width * 0.78)
        let lineHeight = CGFloat(titleSize) * 1.18
        let blockHeight = CGFloat(lines.count) * lineHeight
        var y = size.height * 0.56 + blockHeight / 2 - lift
        let paragraphHeight = blockHeight
        for line in lines {
            drawCentered(
                line,
                font: titleFont,
                color: ClipColorRGBA.white.cgColor.copy(alpha: alpha) ?? spec.accent.cgColor,
                context: context,
                centerY: y,
                size: size
            )
            y -= lineHeight
        }
        let underlineWidth = size.width * 0.16 * intro
        context.setFillColor(spec.accent.cgColor.copy(alpha: alpha) ?? spec.accent.cgColor)
        context.fill(
            CGRect(
                x: (size.width - underlineWidth) / 2,
                y: size.height * 0.56 - paragraphHeight / 2 - 22 - lift,
                width: underlineWidth,
                height: 5
            )
        )
        if let subtitle = spec.subtitle, !subtitle.isEmpty {
            let subtitleFont = font(named: "HelveticaNeue-Medium", size: max(size.height * 0.045, 18))
            let subY = size.height * 0.56 - paragraphHeight / 2 - 72 - lift
            drawCentered(
                subtitle,
                font: subtitleFont,
                color: ClipColorRGBA.white.cgColor.copy(alpha: alpha * 0.82) ?? ClipColorRGBA.white.cgColor,
                context: context,
                centerY: subY,
                size: size
            )
        }
    }

    private static func drawQuoteCard(
        _ spec: SupplementalClipSpec,
        progress: Double,
        context: CGContext,
        size: CGSize
    ) {
        let alpha = min(eased(progress / 0.15), eased((1 - progress) / 0.12))
        context.setFillColor(spec.accent.cgColor.copy(alpha: alpha * 0.9) ?? spec.accent.cgColor)
        context.fill(CGRect(x: size.width * 0.12, y: size.height * 0.2, width: 7, height: size.height * 0.6))
        let quoteFont = font(named: "HelveticaNeue-Medium", size: max(size.height * 0.06, 24))
        let lines = wrap(
            "“" + spec.title + "”",
            font: quoteFont,
            maxWidth: size.width * 0.66
        )
        let lineHeight = CTFontGetSize(quoteFont) * 1.25
        var y = size.height * 0.5 + CGFloat(lines.count) * lineHeight / 2
        for line in lines {
            drawLeft(
                line,
                font: quoteFont,
                color: ClipColorRGBA.white.cgColor.copy(alpha: alpha) ?? ClipColorRGBA.white.cgColor,
                context: context,
                x: size.width * 0.17,
                baselineCenterY: y
            )
            y -= lineHeight
        }
        if let subtitle = spec.subtitle, !subtitle.isEmpty {
            let font = font(named: "HelveticaNeue-Italic", size: max(size.height * 0.035, 16))
            drawLeft(
                "— " + subtitle,
                font: font,
                color: spec.accent.cgColor.copy(alpha: alpha) ?? spec.accent.cgColor,
                context: context,
                x: size.width * 0.17,
                baselineCenterY: size.height * 0.28
            )
        }
    }

    private static func drawCountdown(
        _ spec: SupplementalClipSpec,
        frame: Int,
        frameCount: Int,
        context: CGContext,
        size: CGSize
    ) {
        let seconds = Double(spec.duration.num) / Double(spec.duration.den)
        let fps = Double(spec.frameRate.num) / Double(spec.frameRate.den)
        let elapsed = Double(frame) / fps
        let remaining = max(1, Int(ceil(seconds - elapsed)))
        let progress = frameCount > 1 ? Double(frame) / Double(frameCount) : 0
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) * 0.24
        context.setLineWidth(max(size.height * 0.018, 6))
        context.setStrokeColor(ClipColorRGBA.white.cgColor.copy(alpha: 0.18) ?? ClipColorRGBA.white.cgColor)
        context.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * CGFloat.pi, clockwise: false)
        context.strokePath()
        context.setStrokeColor(spec.accent.cgColor)
        context.addArc(
            center: center,
            radius: radius,
            startAngle: CGFloat.pi / 2,
            endAngle: CGFloat.pi / 2 - 2 * CGFloat.pi * CGFloat(progress),
            clockwise: true
        )
        context.strokePath()
        let numberFont = font(named: "HelveticaNeue-Bold", size: radius * 1.15)
        drawCentered(
            "\(remaining)",
            font: numberFont,
            color: ClipColorRGBA.white.cgColor,
            context: context,
            centerY: center.y,
            size: size
        )
        if !spec.title.isEmpty {
            let labelFont = font(named: "HelveticaNeue-Medium", size: max(size.height * 0.05, 18))
            drawCentered(
                spec.title,
                font: labelFont,
                color: spec.accent.cgColor,
                context: context,
                centerY: size.height * 0.2,
                size: size
            )
        }
    }

    private static func drawSweep(
        _ spec: SupplementalClipSpec,
        progress: Double,
        context: CGContext,
        size: CGSize
    ) {
        let phase = progress * 2 * Double.pi
        for index in 0..<7 {
            let offset = Double(index) / 7
            let x = (CGFloat(offset) + CGFloat(sin(phase + Double(index)) * 0.05)) * size.width
            let width = size.width * 0.045
            let skew = size.height * 0.35
            let alpha = 0.06 + 0.1 * (Double(index % 2) + 1)
            context.setFillColor(spec.accent.cgColor.copy(alpha: alpha) ?? spec.accent.cgColor)
            context.beginPath()
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x + width, y: 0))
            context.addLine(to: CGPoint(x: x + width + skew, y: size.height))
            context.addLine(to: CGPoint(x: x + skew, y: size.height))
            context.closePath()
            context.fillPath()
        }
        if !spec.title.isEmpty {
            let titleFont = font(named: "HelveticaNeue-Bold", size: max(size.height * 0.09, 26))
            drawCentered(
                spec.title,
                font: titleFont,
                color: ClipColorRGBA.white.cgColor,
                context: context,
                centerY: size.height * 0.56,
                size: size
            )
        }
        if let subtitle = spec.subtitle, !subtitle.isEmpty {
            let subFont = font(named: "HelveticaNeue-Medium", size: max(size.height * 0.04, 16))
            drawCentered(
                subtitle,
                font: subFont,
                color: spec.accent.cgColor,
                context: context,
                centerY: size.height * 0.4,
                size: size
            )
        }
    }

    // MARK: - Text

    private static func font(named name: String, size: CGFloat) -> CTFont {
        CTFontCreateWithName(name as CFString, size, nil)
    }

    private static func line(
        _ text: String,
        font: CTFont,
        color: CGColor
    ) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        return CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: attributes)
        )
    }

    private static func wrap(
        _ text: String,
        font: CTFont,
        maxWidth: CGFloat
    ) -> [String] {
        let paragraphs = text.components(separatedBy: "\n")
        var lines: [String] = []
        for paragraph in paragraphs {
            var current = ""
            for character in paragraph {
                let candidate = current + String(character)
                let candidateLine = line(
                    candidate,
                    font: font,
                    color: ClipColorRGBA.white.cgColor
                )
                let width = CGFloat(CTLineGetTypographicBounds(candidateLine, nil, nil, nil))
                if width > maxWidth, !current.isEmpty {
                    lines.append(current)
                    current = String(character)
                } else {
                    current = candidate
                }
            }
            if !current.isEmpty {
                lines.append(current)
            }
        }
        return lines.isEmpty ? [""] : lines
    }

    private static func drawCentered(
        _ text: String,
        font: CTFont,
        color: CGColor,
        context: CGContext,
        centerY: CGFloat,
        size: CGSize
    ) {
        let ctLine = line(text, font: font, color: color)
        let width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        context.textMatrix = .identity
        context.textPosition = CGPoint(
            x: (size.width - width) / 2,
            y: centerY - CTFontGetSize(font) * 0.35
        )
        CTLineDraw(ctLine, context)
    }

    private static func drawLeft(
        _ text: String,
        font: CTFont,
        color: CGColor,
        context: CGContext,
        x: CGFloat,
        baselineCenterY: CGFloat
    ) {
        let ctLine = line(text, font: font, color: color)
        context.textMatrix = .identity
        context.textPosition = CGPoint(
            x: x,
            y: baselineCenterY - CTFontGetSize(font) * 0.35
        )
        CTLineDraw(ctLine, context)
    }
}

/// Renders a `SupplementalClipSpec` into a real H.264 `.mov` using
/// AVAssetWriter. Same spec and frame index always produce the same picture.
public struct SupplementalClipRenderer: Sendable {
    public init() {}

    public func render(
        _ spec: SupplementalClipSpec,
        to url: URL
    ) async throws -> URL {
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        } catch {
            throw SupplementalClipError.cannotWrite
        }
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: spec.width,
                AVVideoHeightKey: spec.height
            ]
        )
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: spec.width,
                kCVPixelBufferHeightKey as String: spec.height
            ]
        )
        guard writer.canAdd(input) else {
            throw SupplementalClipError.writerFailed
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw SupplementalClipError.writerFailed
        }
        writer.startSession(atSourceTime: .zero)

        let frames = spec.frameCount
        let fps = Double(spec.frameRate.num) / Double(spec.frameRate.den)
        let timescale: Int32 = 600
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(4))
            }
            let buffer = try Self.pixelBuffer(for: spec, frame: frame, frames: frames)
            let time = CMTime(
                value: Int64((Double(frame) / fps * Double(timescale)).rounded()),
                timescale: timescale
            )
            guard adaptor.append(buffer, withPresentationTime: time) else {
                throw SupplementalClipError.writerFailed
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else {
            throw SupplementalClipError.writerFailed
        }
        return url
    }

    private static func pixelBuffer(
        for spec: SupplementalClipSpec,
        frame: Int,
        frames: Int
    ) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            spec.width,
            spec.height,
            kCVPixelFormatType_32BGRA,
            nil,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw SupplementalClipError.writerFailed
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(
                  data: base,
                  width: spec.width,
                  height: spec.height,
                  bitsPerComponent: 8,
                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                      | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else {
            throw SupplementalClipError.writerFailed
        }
        SupplementalClipFrameRenderer.draw(
            spec,
            frame: frame,
            frameCount: frames,
            context: context
        )
        return buffer
    }
}

// swiftlint:enable file_length function_body_length function_parameter_count identifier_name type_body_length
