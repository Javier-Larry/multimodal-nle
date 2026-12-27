import SwiftUI
import TimelineCore

/// Resolve-like wheel for the two chroma controls the model actually has.
/// X is temperature, Y is tint; the crosshair holds until drag ends so one
/// gesture produces one undo entry.
///
/// The disc is inset inside a calibration tick ring. Drag coordinates map to
/// the disc radius, so the visual rim and the committed ±1 range stay identical.
struct TemperatureTintWheel: View {
    let color: ClipColorGrade
    let onCommit: (Double, Double) -> Void

    @State private var dragPoint: CGPoint?

    private let ringInset: CGFloat = 7
    private let tickCount = 48

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let frame = CGRect(
                x: (proxy.size.width - side) / 2,
                y: (proxy.size.height - side) / 2,
                width: side,
                height: side
            )
            let geometry = WheelGeometry(
                center: CGPoint(x: side / 2, y: side / 2),
                radius: max(side / 2 - ringInset, 1)
            )
            Canvas { context, _ in
                drawTickRing(context: context, geometry: geometry)
                drawGlassDisc(context: context, geometry: geometry)
                drawGraticule(context: context, geometry: geometry)
                drawHandle(context: context, geometry: geometry)
            }
            .frame(width: side, height: side)
            .position(x: frame.midX, y: frame.midY)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragPoint = clamp(value.location, around: geometry)
                    }
                    .onEnded { value in
                        let point = clamp(value.location, around: geometry)
                        dragPoint = nil
                        let temperature = Double(
                            (point.x - geometry.center.x) / geometry.radius
                        )
                        let tint = Double(
                            (geometry.center.y - point.y) / geometry.radius
                        )
                        onCommit(temperature, tint)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("色温与色调")
            .accessibilityValue(
                Text(
                    String(
                        format: "色温 %+.2f，色调 %+.2f",
                        color.temperature,
                        color.tint
                    )
                )
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct WheelGeometry {
    let center: CGPoint
    let radius: CGFloat
}

// MARK: - Drawing

private extension TemperatureTintWheel {
    func drawTickRing(context: GraphicsContext, geometry: WheelGeometry) {
        let ticks = tickPaths(geometry: geometry)
        context.stroke(
            ticks.minor,
            with: .color(InstrumentColor.smoke.color(opacity: 0.36)),
            lineWidth: 0.75
        )
        context.stroke(
            ticks.major,
            with: .color(InstrumentColor.linen.color(opacity: 0.64)),
            lineWidth: 1
        )
        context.stroke(
            ringPath(center: geometry.center, radius: geometry.radius + 0.75),
            with: .color(InstrumentColor.edgeLight.color(opacity: 0.55)),
            lineWidth: 1
        )
    }

    func tickPaths(
        geometry: WheelGeometry
    ) -> (major: Path, minor: Path) {
        var major = Path()
        var minor = Path()
        for index in 0..<tickCount {
            let angle = CGFloat(index) / CGFloat(tickCount) * .pi * 2 - .pi / 2
            let direction = CGPoint(x: cos(angle), y: sin(angle))
            let isMajor = index % 4 == 0
            let inner = geometry.radius + 2
            let outer = geometry.radius + (isMajor ? 6.5 : 4)
            var tick = Path()
            tick.move(
                to: CGPoint(
                    x: geometry.center.x + direction.x * inner,
                    y: geometry.center.y + direction.y * inner
                )
            )
            tick.addLine(
                to: CGPoint(
                    x: geometry.center.x + direction.x * outer,
                    y: geometry.center.y + direction.y * outer
                )
            )
            if isMajor {
                major.addPath(tick)
            } else {
                minor.addPath(tick)
            }
        }
        return (major: major, minor: minor)
    }

    /// Near-black glass with a restrained two-axis chroma field: cool/warm on
    /// X, magenta/green on Y, matching the values the model actually stores.
    func drawGlassDisc(context: GraphicsContext, geometry: WheelGeometry) {
        let center = geometry.center
        let radius = geometry.radius
        let rect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let disc = Path(ellipseIn: rect)
        context.drawLayer { layer in
            layer.clip(to: disc)
            fillDisc(into: &layer, rect: rect, disc: disc, geometry: geometry)
        }
        context.stroke(
            ringPath(center: center, radius: radius - 0.75),
            with: .color(InstrumentColor.bone.color(opacity: 0.14)),
            lineWidth: 1
        )
    }

    func fillDisc(
        into layer: inout GraphicsContext,
        rect: CGRect,
        disc: Path,
        geometry: WheelGeometry
    ) {
        layer.fill(disc, with: .color(InstrumentColor.glassDeep.color))
        fillChromaAxes(into: &layer, rect: rect, center: geometry.center)
        fillVignette(into: &layer, disc: disc, geometry: geometry)
    }

    func fillChromaAxes(
        into layer: inout GraphicsContext,
        rect: CGRect,
        center: CGPoint
    ) {
        let area = Path(rect)
        layer.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [
                    InstrumentColor.mercury.color(opacity: 0.46),
                    InstrumentColor.glassDeep.color(opacity: 0),
                    InstrumentColor.cadmium.color(opacity: 0.50)
                ]),
                startPoint: CGPoint(x: rect.minX, y: center.y),
                endPoint: CGPoint(x: rect.maxX, y: center.y)
            )
        )
        layer.fill(
            area,
            with: .linearGradient(
                Gradient(colors: [
                    InstrumentColor.markerPurple.color(opacity: 0.40),
                    InstrumentColor.glassDeep.color(opacity: 0),
                    InstrumentColor.success.color(opacity: 0.34)
                ]),
                startPoint: CGPoint(x: center.x, y: rect.minY),
                endPoint: CGPoint(x: center.x, y: rect.maxY)
            )
        )
    }

    func fillVignette(
        into layer: inout GraphicsContext,
        disc: Path,
        geometry: WheelGeometry
    ) {
        layer.fill(
            disc,
            with: .radialGradient(
                Gradient(colors: [
                    InstrumentColor.glassDeep.color(opacity: 0),
                    InstrumentColor.glassDeep.color(opacity: 0.18),
                    InstrumentColor.glassDeep.color(opacity: 0.58)
                ]),
                center: geometry.center,
                startRadius: geometry.radius * 0.24,
                endRadius: geometry.radius
            )
        )
    }

    func drawGraticule(context: GraphicsContext, geometry: WheelGeometry) {
        let center = geometry.center
        let radius = geometry.radius
        var cross = Path()
        cross.move(to: CGPoint(x: center.x - radius, y: center.y))
        cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: center.y - radius))
        cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        context.stroke(
            cross,
            with: .color(InstrumentColor.bone.color(opacity: 0.16)),
            lineWidth: 0.5
        )
        context.stroke(
            ringPath(center: center, radius: radius * 0.5),
            with: .color(InstrumentColor.bone.color(opacity: 0.12)),
            lineWidth: 0.5
        )
        context.stroke(
            graticuleTicks(geometry: geometry),
            with: .color(InstrumentColor.linen.color(opacity: 0.36)),
            lineWidth: 0.75
        )
        context.fill(
            Path(
                ellipseIn: CGRect(
                    x: center.x - 1,
                    y: center.y - 1,
                    width: 2,
                    height: 2
                )
            ),
            with: .color(InstrumentColor.linen.color(opacity: 0.62))
        )
    }

    func graticuleTicks(geometry: WheelGeometry) -> Path {
        let center = geometry.center
        let half = geometry.radius * 0.5
        let tickLength: CGFloat = 2.5
        var ticks = Path()
        for sign in [-CGFloat(1), CGFloat(1)] {
            let offset = half * sign
            ticks.move(
                to: CGPoint(x: center.x + offset, y: center.y - tickLength)
            )
            ticks.addLine(
                to: CGPoint(x: center.x + offset, y: center.y + tickLength)
            )
            ticks.move(
                to: CGPoint(x: center.x - tickLength, y: center.y + offset)
            )
            ticks.addLine(
                to: CGPoint(x: center.x + tickLength, y: center.y + offset)
            )
        }
        return ticks
    }

    func drawHandle(context: GraphicsContext, geometry: WheelGeometry) {
        let point = dragPoint ?? owningPoint(in: geometry)
        let handleRadius: CGFloat = 5
        let rect = CGRect(
            x: point.x - handleRadius,
            y: point.y - handleRadius,
            width: handleRadius * 2,
            height: handleRadius * 2
        )
        context.fill(
            Path(ellipseIn: rect),
            with: .color(InstrumentColor.glassDeep.color.opacity(0.88))
        )
        context.stroke(
            ringPath(center: point, radius: handleRadius),
            with: .color(InstrumentColor.bone.color),
            lineWidth: 1.5
        )
        let dot = CGRect(
            x: point.x - 1.75,
            y: point.y - 1.75,
            width: 3.5,
            height: 3.5
        )
        context.fill(
            Path(ellipseIn: dot),
            with: .color(InstrumentColor.cadmium.color)
        )
    }

    func ringPath(center: CGPoint, radius: CGFloat) -> Path {
        Path(
            ellipseIn: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        )
    }

    func owningPoint(in geometry: WheelGeometry) -> CGPoint {
        CGPoint(
            x: geometry.center.x + CGFloat(color.temperature) * geometry.radius,
            y: geometry.center.y - CGFloat(color.tint) * geometry.radius
        )
    }

    func clamp(
        _ point: CGPoint,
        around geometry: WheelGeometry
    ) -> CGPoint {
        let deltaX = point.x - geometry.center.x
        let deltaY = point.y - geometry.center.y
        let length = max(sqrt(deltaX * deltaX + deltaY * deltaY), 0.001)
        let limit = geometry.radius
        guard length > limit else { return point }
        return CGPoint(
            x: geometry.center.x + deltaX / length * limit,
            y: geometry.center.y + deltaY / length * limit
        )
    }
}
