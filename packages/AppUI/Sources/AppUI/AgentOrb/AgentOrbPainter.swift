// swiftlint:disable file_length
import SwiftUI

struct AgentOrbCanvasView: View {
    let frame: AgentOrbFrame
    var reduceTransparency = false

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, _ in
            AgentOrbPainter.draw(
                frame: frame,
                in: context,
                reduceTransparency: reduceTransparency
            )
        }
        .frame(width: frame.canvasSize.width, height: frame.canvasSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// swiftlint:disable:next type_body_length
enum AgentOrbPainter {
    static func draw(
        frame: AgentOrbFrame,
        in context: GraphicsContext,
        reduceTransparency: Bool
    ) {
        guard frame.coreRadius > 0 else { return }
        let palette = Palette(activity: frame.activity)
        drawHalo(frame: frame, palette: palette, in: context)
        drawBackEdges(frame: frame, palette: palette, in: context)
        drawOrbits(
            paths: frame.backOrbits,
            nodes: frame.backNodes,
            palette: palette,
            isFront: false,
            in: context
        )
        if frame.highDetail && !reduceTransparency {
            drawEdgeGlow(
                frame: frame,
                palette: palette,
                in: context
            )
        }
        drawFaces(frame: frame, palette: palette, in: context)
        if frame.highDetail && !reduceTransparency {
            drawInnerLight(frame: frame, palette: palette, in: context)
        }
        drawEdges(frame: frame, palette: palette, in: context)
        drawGlints(frame: frame, in: context)
        drawOrbits(
            paths: frame.frontOrbits,
            nodes: frame.frontNodes,
            palette: palette,
            isFront: true,
            in: context
        )
    }

    private struct Palette {
        let edge: InstrumentRGB
        let orbit: InstrumentRGB
        let halo: InstrumentRGB

        init(activity: AgentOrbActivity) {
            if activity == .attention {
                edge = InstrumentColor.warning
                orbit = InstrumentColor.cadmium
                halo = InstrumentColor.warning
            } else {
                edge = InstrumentColor.orbCyan
                orbit = InstrumentColor.orbOrbit
                halo = InstrumentColor.orbOrbit
            }
        }
    }

    private static func drawHalo(
        frame: AgentOrbFrame,
        palette: Palette,
        in context: GraphicsContext
    ) {
        let radius = frame.haloRadius
        guard radius > 0 else { return }
        let glow = Double(frame.glow)
        let rect = CGRect(
            x: frame.center.x - radius,
            y: frame.center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let gradient = Gradient(stops: [
            .init(color: palette.halo.color(opacity: 0.44 * glow), location: 0),
            .init(color: palette.edge.color(opacity: 0.2 * glow), location: 0.44),
            .init(color: Color.clear, location: 1)
        ])
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                gradient,
                center: frame.center,
                startRadius: 0,
                endRadius: radius
            )
        )
    }

    private static func drawEdgeGlow(
        frame: AgentOrbFrame,
        palette: Palette,
        in context: GraphicsContext
    ) {
        let width = max(1.0, min(frame.canvasSize.width, frame.canvasSize.height) * 0.008)
        let radius = max(2.0, frame.canvasSize.width * 0.032)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.addFilter(.blur(radius: radius))
            for edge in frame.edges {
                let path = linePath(from: edge.start, to: edge.end)
                let alpha = Double(edge.alpha)
                layer.stroke(
                    path,
                    with: .color(palette.edge.color(opacity: alpha * 0.56)),
                    style: StrokeStyle(lineWidth: width * 2.2, lineCap: .round)
                )
                layer.stroke(
                    path,
                    with: .color(palette.edge.color(opacity: alpha * 0.3)),
                    style: StrokeStyle(lineWidth: width * 4, lineCap: .round)
                )
            }
        }
    }

    private static func drawBackEdges(
        frame: AgentOrbFrame,
        palette: Palette,
        in context: GraphicsContext
    ) {
        guard frame.highDetail || frame.showOrbits else { return }
        let width = max(0.55, min(frame.canvasSize.width, frame.canvasSize.height) * 0.0055)
        for edge in frame.backEdges {
            context.stroke(
                linePath(from: edge.start, to: edge.end),
                with: .color(palette.orbit.color(opacity: Double(edge.alpha) * 0.95)),
                style: StrokeStyle(lineWidth: width, lineCap: .round)
            )
        }
    }

    private static func drawFaces(
        frame: AgentOrbFrame,
        palette: Palette,
        in context: GraphicsContext
    ) {
        for face in frame.faces {
            guard face.points.count == 3 else { continue }
            let path = facePath(face.points)
            let bounds = boundingRect(of: face.points)
            let shade = Double(face.shade)
            let rim = Double(face.rim)
            let lit = max(0, shade - 0.5)
            var highlight = mix(
                InstrumentColor.orbDeep,
                InstrumentColor.orbMid,
                amount: 0.3 + 0.56 * shade
            )
            highlight = mix(
                highlight,
                palette.edge,
                amount: 0.1 + 0.35 * rim + 0.6 * lit
            )
            highlight = mix(highlight, InstrumentColor.orbIce, amount: 1.15 * lit)
            let shadow = mix(
                InstrumentColor.orbDeep,
                InstrumentColor.orbMid,
                amount: 0.04 + 0.25 * shade
            )
            context.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [
                        highlight.color(opacity: 0.95),
                        shadow.color(opacity: 0.96)
                    ]),
                    startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                    endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)
                )
            )
            if rim > 0.38 {
                context.stroke(
                    path,
                    with: .color(palette.edge.color(opacity: 0.18 + 0.3 * rim)),
                    lineWidth: max(0.7, frame.canvasSize.width * 0.006)
                )
            }
        }
    }

    private static func drawInnerLight(
        frame: AgentOrbFrame,
        palette: Palette,
        in context: GraphicsContext
    ) {
        let radius = frame.coreRadius * 0.92
        let glow = Double(frame.glow)
        let rect = CGRect(
            x: frame.center.x - radius,
            y: frame.center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let gradient = Gradient(stops: [
            .init(color: InstrumentColor.orbIce.color(opacity: 0.36 * glow), location: 0),
            .init(color: palette.edge.color(opacity: 0.17 * glow), location: 0.45),
            .init(color: Color.clear, location: 1)
        ])
        context.fill(
            Path(ellipseIn: rect),
            with: .radialGradient(
                gradient,
                center: frame.center,
                startRadius: 0,
                endRadius: radius
            )
        )
    }

    private static func drawEdges(
        frame: AgentOrbFrame,
        palette: Palette,
        in context: GraphicsContext
    ) {
        let size = min(frame.canvasSize.width, frame.canvasSize.height)
        let width = max(0.65, size * 0.0095)
        let glow = 0.78 + 0.22 * Double(frame.glow)
        for edge in frame.edges {
            let path = linePath(from: edge.start, to: edge.end)
            let alpha = min(1, Double(edge.alpha) * glow)
            context.stroke(
                path,
                with: .color(palette.edge.color(opacity: alpha)),
                style: StrokeStyle(
                    lineWidth: width,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            context.stroke(
                path,
                with: .color(InstrumentColor.orbIce.color(opacity: alpha * 0.5)),
                style: StrokeStyle(
                    lineWidth: width * 0.45,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }

    private static func drawGlints(
        frame: AgentOrbFrame,
        in context: GraphicsContext
    ) {
        let count = frame.highDetail ? 2 : 1
        let glints = frame.glintPoints.prefix(count)
        let core = max(0.9, min(frame.canvasSize.width, frame.canvasSize.height) * 0.008)
        for (index, point) in glints.enumerated() {
            let radius = index == 0 ? core : core * 0.72
            let outer = gradientCircle(
                center: point,
                radius: radius * 5,
                inner: InstrumentColor.orbIce.color(opacity: 0.36),
                outer: Color.clear
            )
            context.fill(outer.path, with: outer.shading)
            context.fill(
                Path(ellipseIn: circleRect(center: point, radius: radius)),
                with: .color(InstrumentColor.orbIce.color(opacity: 0.9))
            )
        }
    }

    /// Flat, tintable crystal used where the icon must inherit a navigation
    /// colour instead of competing with the live oracle.
    static func drawMark(
        frame: AgentOrbFrame,
        tint: Color,
        in context: GraphicsContext
    ) {
        guard frame.coreRadius > 0 else { return }
        let lineWidth = max(0.8, min(frame.canvasSize.width, frame.canvasSize.height) * 0.055)
        for face in frame.faces where face.points.count == 3 {
            context.fill(
                facePath(face.points),
                with: .color(tint.opacity(0.08 + 0.2 * Double(face.shade)))
            )
        }
        for edge in frame.edges {
            context.stroke(
                linePath(from: edge.start, to: edge.end),
                with: .color(tint.opacity(0.42 + 0.48 * Double(edge.alpha))),
                style: StrokeStyle(
                    lineWidth: lineWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }

    private static func drawOrbits(
        paths: [AgentOrbOrbitPath],
        nodes: [AgentOrbOrbitNode],
        palette: Palette,
        isFront: Bool,
        in context: GraphicsContext
    ) {
        for path in paths {
            guard path.points.count >= 2 else { continue }
            var line = Path()
            line.move(to: path.points[0])
            for point in path.points.dropFirst() {
                line.addLine(to: point)
            }
            let color = path.isTrail
                ? mix(palette.edge, InstrumentColor.orbIce, amount: 0.34)
                : palette.orbit
            let base = Double(path.alpha) * (isFront ? 1.0 : 0.78)
            context.stroke(
                line,
                with: .color(color.color(opacity: base)),
                style: StrokeStyle(
                    lineWidth: path.width,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
        for node in nodes {
            let alpha = isFront ? 1.0 : 0.6
            let halo = gradientCircle(
                center: node.point,
                radius: node.radius * 3.4,
                inner: palette.edge.color(opacity: 0.32 * alpha),
                outer: Color.clear
            )
            context.fill(halo.path, with: halo.shading)
            context.fill(
                Path(ellipseIn: circleRect(center: node.point, radius: node.radius)),
                with: .color(InstrumentColor.orbIce.color(opacity: 0.92 * alpha))
            )
            context.fill(
                Path(ellipseIn: circleRect(center: node.point, radius: node.radius * 0.55)),
                with: .color(palette.edge.color(opacity: 0.95 * alpha))
            )
        }
    }

    private static func facePath(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.move(to: points[0])
        path.addLine(to: points[1])
        path.addLine(to: points[2])
        path.closeSubpath()
        return path
    }

    private static func linePath(from start: CGPoint, to end: CGPoint) -> Path {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        return path
    }

    private static func boundingRect(of points: [CGPoint]) -> CGRect {
        var minimumX = points[0].x
        var maximumX = points[0].x
        var minimumY = points[0].y
        var maximumY = points[0].y
        for point in points.dropFirst() {
            minimumX = min(minimumX, point.x)
            maximumX = max(maximumX, point.x)
            minimumY = min(minimumY, point.y)
            maximumY = max(maximumY, point.y)
        }
        return CGRect(
            x: minimumX,
            y: minimumY,
            width: max(maximumX - minimumX, 1),
            height: max(maximumY - minimumY, 1)
        )
    }

    private static func circleRect(center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
    }

    private static func gradientCircle(
        center: CGPoint,
        radius: CGFloat,
        inner: Color,
        outer: Color
    ) -> (path: Path, shading: GraphicsContext.Shading) {
        let path = Path(ellipseIn: circleRect(center: center, radius: radius))
        let shading = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [inner, outer]),
            center: center,
            startRadius: 0,
            endRadius: radius
        )
        return (path, shading)
    }

    private static func mix(
        _ first: InstrumentRGB,
        _ second: InstrumentRGB,
        amount: Double
    ) -> InstrumentRGB {
        let ratio = min(max(amount, 0), 1)
        return InstrumentRGB(
            red: first.red + (second.red - first.red) * ratio,
            green: first.green + (second.green - first.green) * ratio,
            blue: first.blue + (second.blue - first.blue) * ratio
        )
    }
}
