// swiftlint:disable cyclomatic_complexity
import CoreGraphics
import Foundation

/// Rasterizes a `LottieDocument` into transparent `CGImage`s with CoreGraphics.
///
/// Rendering is stateless and deterministic: the same document, frame and size
/// always produce identical pixels. When `size` differs from the document size
/// the composition is aspect-fit and centered without cropping.
public struct LottieRenderer: Sendable {
    public init() {}

    /// Renders the composition at an absolute composition frame.
    public func renderFrame(
        of document: LottieDocument,
        atFrame frame: Double,
        size: CGSize? = nil
    ) throws(LottieError) -> CGImage {
        let requested = size ?? CGSize(width: CGFloat(document.width), height: CGFloat(document.height))
        let dimensions = try LottieCanvas.dimensions(for: requested)
        guard frame.isFinite else { throw .invalidFrame }
        let width = dimensions.width
        let height = dimensions.height
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw .renderFailed
        }
        try LottieCanvas.draw(document: document, frame: frame, into: context, width: width, height: height)
        guard let image = context.makeImage() else { throw .renderFailed }
        return image
    }

    /// Renders the composition at `time` seconds from `document.inPoint`.
    public func renderFrame(
        of document: LottieDocument,
        atTime time: Double,
        size: CGSize? = nil
    ) throws(LottieError) -> CGImage {
        guard time.isFinite else { throw .invalidFrame }
        return try renderFrame(of: document, atFrame: document.inPoint + time * document.frameRate, size: size)
    }
}

/// Shared canvas set-up used by still rendering and movie export so both
/// paths produce the same pixels.
enum LottieCanvas {
    static let maximumDimension = 8192

    static func dimensions(for size: CGSize) throws(LottieError) -> (width: Int, height: Int) {
        let width = Double(size.width)
        let height = Double(size.height)
        guard width.isFinite, height.isFinite, width >= 1, height >= 1,
              width <= Double(maximumDimension), height <= Double(maximumDimension) else {
            throw .invalidRenderSize
        }
        let roundedWidth = Int(width.rounded())
        let roundedHeight = Int(height.rounded())
        guard roundedWidth >= 1, roundedHeight >= 1,
              roundedWidth <= maximumDimension, roundedHeight <= maximumDimension else {
            throw .invalidRenderSize
        }
        return (roundedWidth, roundedHeight)
    }

    /// Draws `document` at `frame` into `context`. The context is expected to
    /// be a fresh bitmap context whose rows start at the top; the drawing is
    /// transparent outside the composition and fully overwrites the rect.
    static func draw(
        document: LottieDocument,
        frame: Double,
        into context: CGContext,
        width: Int,
        height: Int
    ) throws(LottieError) {
        guard frame.isFinite else { throw .invalidFrame }
        guard document.width > 0, document.height > 0, document.frameRate > 0, document.frameRate.isFinite else {
            throw .invalidDocument("document has non-positive dimensions or frame rate")
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        // Bitmap contexts use CoreGraphics' y-up space; Lottie is y-down with
        // the origin at the top-left, so flip before fitting the composition.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let documentWidth = CGFloat(document.width)
        let documentHeight = CGFloat(document.height)
        let scale = min(CGFloat(width) / documentWidth, CGFloat(height) / documentHeight)
        let offsetX = (CGFloat(width) - documentWidth * scale) / 2
        let offsetY = (CGFloat(height) - documentHeight * scale) / 2
        context.translateBy(x: offsetX, y: offsetY)
        context.scaleBy(x: scale, y: scale)
        let assets = Dictionary(document.assets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let drawer = LottieFrameDrawer(document: document, assets: assets)
        try drawer.draw(in: context, atFrame: frame)
    }
}

/// Paints one frame of a document. Shapes are flattened to contours, trimmed,
/// then filled and stroked in item order (fills before strokes per group).
private struct LottieFrameDrawer {
    let document: LottieDocument
    let assets: [String: LottieAsset]

    func draw(in context: CGContext, atFrame frame: Double) throws(LottieError) {
        try drawLayers(document.layers, in: context, atFrame: frame, assetStack: [])
    }

    // MARK: - Layers

    private func drawLayers(
        _ layers: [LottieLayer],
        in context: CGContext,
        atFrame frame: Double,
        assetStack: [String]
    ) throws(LottieError) {
        // The layers array lists the topmost layer first; CoreGraphics paints
        // in call order, so walk it backwards to preserve stacking.
        for layer in layers.reversed() {
            guard !layer.hidden, frame >= layer.inPoint, frame < layer.outPoint else { continue }
            try drawLayer(layer, in: context, atFrame: frame, assetStack: assetStack)
        }
    }

    private func drawLayer(
        _ layer: LottieLayer,
        in context: CGContext,
        atFrame frame: Double,
        assetStack: [String]
    ) throws(LottieError) {
        switch layer.kind {
        case .null, .other:
            return
        case .shape, .precomposition, .solid:
            break
        }
        // Keyframes and animation are stored on the layer's own timeline; `st`
        // shifts that timeline against the composition.
        let localFrame = frame - layer.startTime
        let opacity = resolvedOpacity(layer.transform.opacity.value(atFrame: localFrame))
        guard opacity > 0 else { return }
        context.saveGState()
        let usesTransparencyLayer = opacity < 0.999
        if usesTransparencyLayer {
            context.setAlpha(opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        apply(layer.transform, atFrame: localFrame, in: context)
        switch layer.kind {
        case .shape:
            try drawShapeList(layer.shapes, in: context, atFrame: localFrame)
        case .solid:
            drawSolid(layer, in: context)
        case .precomposition:
            try drawPrecomposition(layer, in: context, atFrame: localFrame, assetStack: assetStack)
        case .null, .other:
            break
        }
        if usesTransparencyLayer { context.endTransparencyLayer() }
        context.restoreGState()
    }

    private func drawSolid(_ layer: LottieLayer, in context: CGContext) {
        guard let color = layer.solidColor else { return }
        let width = layer.solidWidth ?? Double(document.width)
        let height = layer.solidHeight ?? Double(document.height)
        guard width > 0, height > 0 else { return }
        let alpha = clamp(color.alpha)
        guard alpha > 0 else { return }
        context.setFillColor(
            red: CGFloat(clamp(color.red)),
            green: CGFloat(clamp(color.green)),
            blue: CGFloat(clamp(color.blue)),
            alpha: CGFloat(alpha)
        )
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
    }

    private func drawPrecomposition(
        _ layer: LottieLayer,
        in context: CGContext,
        atFrame localFrame: Double,
        assetStack: [String]
    ) throws(LottieError) {
        guard let refId = layer.refId, let asset = assets[refId], asset.isPrecomposition else {
            throw .missingAsset(layer.refId ?? "")
        }
        guard !assetStack.contains(refId) else {
            throw .cyclicPrecomposition(refId)
        }
        let width = layer.precompWidth ?? asset.width ?? Double(document.width)
        let height = layer.precompHeight ?? asset.height ?? Double(document.height)
        guard width > 0, height > 0 else { return }
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        // Precomp layers sample their asset on the layer's local timeline.
        try drawLayers(asset.layers, in: context, atFrame: localFrame, assetStack: assetStack + [refId])
        context.restoreGState()
    }

    // MARK: - Shape groups

    private func drawShapeList(_ items: [LottieShapeItem], in context: CGContext, atFrame frame: Double) throws(LottieError) {
        try drawGroupBody(items: items, in: context, atFrame: frame)
    }

    private func drawGroup(
        _ group: LottieShapeGroup,
        in context: CGContext,
        atFrame frame: Double
    ) throws(LottieError) {
        let opacity = resolvedOpacity(group.transform.opacity.value(atFrame: frame))
        guard opacity > 0 else { return }
        context.saveGState()
        let usesTransparencyLayer = opacity < 0.999
        if usesTransparencyLayer {
            context.setAlpha(opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        apply(group.transform, atFrame: frame, in: context)
        try drawGroupBody(items: group.items, in: context, atFrame: frame)
        if usesTransparencyLayer { context.endTransparencyLayer() }
        context.restoreGState()
    }

    private func drawGroupBody(items: [LottieShapeItem], in context: CGContext, atFrame frame: Double) throws(LottieError) {
        var leafContours: [LottieContour] = []
        var fills: [LottieFill] = []
        var strokes: [LottieStroke] = []
        var trims: [LottieTrimPath] = []
        for item in items {
            switch item {
            case .group(let group):
                try drawGroup(group, in: context, atFrame: frame)
            case .rectangle(let rectangle):
                leafContours.append(contentsOf: contours(for: rectangle, atFrame: frame))
            case .ellipse(let ellipse):
                leafContours.append(contentsOf: contours(for: ellipse, atFrame: frame))
            case .path(let path):
                leafContours.append(contentsOf: LottieGeometry.path(path.path, reversed: path.reversed))
            case .fill(let fill):
                fills.append(fill)
            case .stroke(let stroke):
                strokes.append(stroke)
            case .trim(let trim):
                trims.append(trim)
            }
        }
        // Trim modifiers run in item order; each sees the contours produced by
        // the shapes and earlier trims in this group.
        for trim in trims {
            leafContours = LottieGeometry.trim(
                leafContours,
                start: value(trim.start.value(atFrame: frame), 0),
                end: value(trim.end.value(atFrame: frame), 0),
                offset: value(trim.offset.value(atFrame: frame), 0),
                mode: trim.mode
            )
        }
        guard !leafContours.isEmpty else { return }
        // Styles apply to every leaf shape in the same group, as in Lottie.
        for fill in fills {
            draw(fill: fill, contours: leafContours, in: context, atFrame: frame)
        }
        for stroke in strokes {
            draw(stroke: stroke, contours: leafContours, in: context, atFrame: frame)
        }
    }

    private func contours(for rectangle: LottieRectangle, atFrame frame: Double) -> [LottieContour] {
        let position = rectangle.position.value(atFrame: frame)
        let size = rectangle.size.value(atFrame: frame)
        let radius = value(rectangle.roundness.value(atFrame: frame), 0)
        return LottieGeometry.rectangle(
            center: CGPoint(x: value(position, 0), y: value(position, 1)),
            size: CGSize(width: value(size, 0), height: value(size, 1)),
            radius: CGFloat(max(0, radius)),
            reversed: rectangle.reversed
        )
    }

    private func contours(for ellipse: LottieEllipse, atFrame frame: Double) -> [LottieContour] {
        let position = ellipse.position.value(atFrame: frame)
        let size = ellipse.size.value(atFrame: frame)
        return LottieGeometry.ellipse(
            center: CGPoint(x: value(position, 0), y: value(position, 1)),
            size: CGSize(width: value(size, 0), height: value(size, 1)),
            reversed: ellipse.reversed
        )
    }

    // MARK: - Painting

    private func draw(fill: LottieFill, contours: [LottieContour], in context: CGContext, atFrame frame: Double) {
        let color = fill.color.value(atFrame: frame)
        let colorAlpha = color.count > 3 ? clamp(color[3]) : 1
        let alpha = resolvedOpacity(fill.opacity.value(atFrame: frame)) * colorAlpha
        guard alpha > 0 else { return }
        context.setFillColor(
            red: CGFloat(clamp(value(color, 0))),
            green: CGFloat(clamp(value(color, 1))),
            blue: CGFloat(clamp(value(color, 2))),
            alpha: CGFloat(alpha)
        )
        context.addPath(shapePath(for: contours))
        context.fillPath(using: fill.evenOdd ? .evenOdd : .winding)
    }

    private func draw(stroke: LottieStroke, contours: [LottieContour], in context: CGContext, atFrame frame: Double) {
        let width = value(stroke.width.value(atFrame: frame), 0)
        guard width > 0 else { return }
        let color = stroke.color.value(atFrame: frame)
        let colorAlpha = color.count > 3 ? clamp(color[3]) : 1
        let alpha = resolvedOpacity(stroke.opacity.value(atFrame: frame)) * colorAlpha
        guard alpha > 0 else { return }
        context.setStrokeColor(
            red: CGFloat(clamp(value(color, 0))),
            green: CGFloat(clamp(value(color, 1))),
            blue: CGFloat(clamp(value(color, 2))),
            alpha: CGFloat(alpha)
        )
        context.setLineWidth(CGFloat(width))
        switch stroke.lineCap {
        case .butt: context.setLineCap(.butt)
        case .round: context.setLineCap(.round)
        case .square: context.setLineCap(.square)
        }
        switch stroke.lineJoin {
        case .miter: context.setLineJoin(.miter)
        case .round: context.setLineJoin(.round)
        case .bevel: context.setLineJoin(.bevel)
        }
        context.setMiterLimit(CGFloat(max(1, stroke.miterLimit)))
        context.addPath(shapePath(for: contours))
        context.strokePath()
    }

    private func shapePath(for contours: [LottieContour]) -> CGPath {
        let path = CGMutablePath()
        for contour in contours {
            guard let first = contour.points.first else { continue }
            path.move(to: first)
            for point in contour.points.dropFirst() {
                path.addLine(to: point)
            }
            if contour.closed { path.closeSubpath() }
        }
        return path
    }

    // MARK: - Transform helpers

    private func apply(_ transform: LottieTransform, atFrame frame: Double, in context: CGContext) {
        let position = transform.position.value(atFrame: frame)
        let anchor = transform.anchor.value(atFrame: frame)
        let scale = transform.scale.value(atFrame: frame)
        let rotation = transform.rotation.value(atFrame: frame)
        let scaleX = value(scale, 0) / 100
        let scaleY = scale.count > 1 ? value(scale, 1) / 100 : scaleX
        let degrees = value(rotation, 0)
        // Lottie order: translate(position) * rotate * scale * translate(-anchor).
        context.translateBy(x: CGFloat(value(position, 0)), y: CGFloat(value(position, 1)))
        context.rotate(by: CGFloat(degrees * .pi / 180))
        context.scaleBy(x: CGFloat(scaleX), y: CGFloat(scaleY))
        context.translateBy(x: CGFloat(-value(anchor, 0)), y: CGFloat(-value(anchor, 1)))
    }

    private func resolvedOpacity(_ values: [Double]) -> Double {
        clamp((values.first ?? 100) / 100)
    }

    private func value(_ values: [Double], _ index: Int) -> Double {
        index < values.count ? values[index] : 0
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}
// swiftlint:enable cyclomatic_complexity
