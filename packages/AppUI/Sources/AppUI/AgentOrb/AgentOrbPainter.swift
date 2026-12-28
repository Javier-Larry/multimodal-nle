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

// Hollow wireframe painter: only edges, vertex points, orbit trails and soft
// atmosphere are drawn. Faces are never filled, so the shell always reads as
// see-through lattice instead of a solid crystal.
// swiftlint:disable:next type_body_length
enum AgentOrbPainter {
    static func draw(
        frame: AgentOrbFrame,
        in context: GraphicsContext,
        reduceTransparency: Bool
    ) {
        guard frame.coreRadius > 0 else { return }
        let palette = frame.activity.palette
        let plan = frame.activity.paintPlan
        if plan.drawsHalo {
            drawHalo(frame: frame, palette: palette, in: context)
        }
        if plan.strokesBackEdges {
            drawBackEdges(frame: frame, palette: palette, in: context)
        }
        if plan.drawsOrbits {
            drawOrbits(
                paths: frame.backOrbits,
                nodes: frame.backNodes,
                palette: palette,
                isFront: false,
                in: context
            )
        }
        if frame.highDetail && !reduceTransparency {
            drawEdgeGlow(frame: frame, palette: palette, in: context)
        }
        if plan.drawsCoreGlow && frame.highDetail && !reduceTransparency {
            drawInnerLight(frame: frame, palette: palette, in: context)
        }
        if plan.strokesEdges {
            drawEdges(frame: frame, palette: palette, in: context)
        }
        if plan.drawsVertexPoints {
            drawVertexPoints(frame: frame, palette: palette, in: context)
        }
        if plan.drawsOrbits {
            drawOrbits(
                paths: frame.frontOrbits,
                nodes: frame.frontNodes,
                palette: palette,
                isFront: true,
                in: context
            )
        }
    }

    private static func drawHalo(
        frame: AgentOrbFrame,
        palette: AgentOrbPalette,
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
            .init(color: palette.halo.color(opacity: 0.42 * glow), location: 0),
            .init(color: palette.edge.color(opacity: 0.18 * glow), location: 0.44),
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
        palette: AgentOrbPalette,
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
        palette: AgentOrbPalette,
        in context: GraphicsContext
    ) {
        guard frame.highDetail || frame.showOrbits else { return }
        let size = min(frame.canvasSize.width, frame.canvasSize.height)
        let width = max(0.55, size * 0.0052)
        for edge in frame.backEdges {
            context.stroke(
                linePath(from: edge.start, to: edge.end),
                with: .color(palette.backEdge.color(opacity: Double(edge.alpha))),
                style: StrokeStyle(lineWidth: width, lineCap: .round)
            )
        }
    }

    /// A soft interior bloom hints at the core behind the lattice. It is kept
    /// faint so the open faces stay clearly transparent.
    private static func drawInnerLight(
        frame: AgentOrbFrame,
        palette: AgentOrbPalette,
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
            .init(color: palette.core.color(opacity: 0.2 * glow), location: 0),
            .init(color: palette.edge.color(opacity: 0.1 * glow), location: 0.45),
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
        palette: AgentOrbPalette,
        in context: GraphicsContext
    ) {
        let size = min(frame.canvasSize.width, frame.canvasSize.height)
        let width = max(0.7, size * 0.0102)
        let glow = 0.8 + 0.2 * Double(frame.glow)
        for edge in frame.edges {
            let path = linePath(from: edge.start, to: edge.end)
            let alpha = min(1, Double(edge.alpha) * glow)
            // Front-facing edges read thicker; depth fades the far side.
            let depthWidth = width * (0.8 + 0.3 * CGFloat(edge.alpha))
            context.stroke(
                path,
                with: .color(palette.edge.color(opacity: alpha)),
                style: StrokeStyle(
                    lineWidth: depthWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            context.stroke(
                path,
                with: .color(palette.core.color(opacity: alpha * 0.45)),
                style: StrokeStyle(
                    lineWidth: depthWidth * 0.42,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
    }

    private static func drawVertexPoints(
        frame: AgentOrbFrame,
        palette: AgentOrbPalette,
        in context: GraphicsContext
    ) {
        let size = min(frame.canvasSize.width, frame.canvasSize.height)
        let radius = frame.highDetail ? max(0.9, size * 0.0105) : max(0.55, size * 0.018)
        for vertex in frame.vertices {
            let alpha = Double(vertex.alpha)
            let outer = gradientCircle(
                center: vertex.point,
                radius: radius * 4.4,
                inner: palette.edge.color(opacity: 0.34 * alpha),
                outer: Color.clear
            )
            context.fill(outer.path, with: outer.shading)
            context.fill(
                Path(ellipseIn: circleRect(center: vertex.point, radius: radius)),
                with: .color(palette.core.color(opacity: 0.94 * alpha))
            )
        }
    }

    /// Flat, tintable lattice used where the icon must inherit a navigation
    /// colour instead of competing with the live oracle. Like the live orb it
    /// is hollow: edges and vertex points only, no filled faces.
    static func drawMark(
        frame: AgentOrbFrame,
        tint: Color,
        in context: GraphicsContext
    ) {
        guard frame.coreRadius > 0 else { return }
        let size = min(frame.canvasSize.width, frame.canvasSize.height)
        let lineWidth = max(0.8, size * 0.06)
        if frame.highDetail || frame.showOrbits {
            for edge in frame.backEdges {
                context.stroke(
                    linePath(from: edge.start, to: edge.end),
                    with: .color(tint.opacity(min(0.32, Double(edge.alpha) * 2))),
                    style: StrokeStyle(
                        lineWidth: lineWidth * 0.7,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
        }
        for edge in frame.edges {
            context.stroke(
                linePath(from: edge.start, to: edge.end),
                with: .color(tint.opacity(0.5 + 0.43 * Double(edge.alpha))),
                style: StrokeStyle(
                    lineWidth: lineWidth * (0.82 + 0.26 * CGFloat(edge.alpha)),
                    lineCap: .round,
                    lineJoin: .round
                )
            )
        }
        for vertex in frame.vertices where vertex.alpha > 0.5 {
            let radius = max(0.7, size * 0.028)
            context.fill(
                Path(ellipseIn: circleRect(center: vertex.point, radius: radius)),
                with: .color(tint.opacity(0.92))
            )
        }
    }

    private static func drawOrbits(
        paths: [AgentOrbOrbitPath],
        nodes: [AgentOrbOrbitNode],
        palette: AgentOrbPalette,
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
                ? mix(palette.edge, palette.core, amount: 0.34)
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
                with: .color(palette.core.color(opacity: 0.92 * alpha))
            )
            context.fill(
                Path(ellipseIn: circleRect(center: node.point, radius: node.radius * 0.55)),
                with: .color(palette.edge.color(opacity: 0.95 * alpha))
            )
        }
    }

    private static func linePath(from start: CGPoint, to end: CGPoint) -> Path {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        return path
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
