import SwiftUI
import TimelineCore

/// Resolve-like wheel for the two chroma controls the model actually has.
/// X is temperature, Y is tint; the crosshair holds until drag ends so one
/// gesture produces one undo entry.
struct TemperatureTintWheel: View {
    let color: ClipColorGrade
    let onCommit: (Double, Double) -> Void

    @State private var dragPoint: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let frame = CGRect(
                x: (proxy.size.width - side) / 2,
                y: (proxy.size.height - side) / 2,
                width: side,
                height: side
            )
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                .red, .yellow, .green, .cyan, .blue, .purple, .red
                            ]),
                            center: .center
                        )
                    )
                    .opacity(0.55)
                Circle()
                    .fill(
                        RadialGradient(
                            gradient: Gradient(colors: [
                                .black.opacity(0.9), .clear
                            ]),
                            center: .center,
                            startRadius: 2,
                            endRadius: side / 2
                        )
                    )
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    var cross = Path()
                    cross.move(to: CGPoint(x: center.x - side / 2, y: center.y))
                    cross.addLine(to: CGPoint(x: center.x + side / 2, y: center.y))
                    cross.move(to: CGPoint(x: center.x, y: center.y - side / 2))
                    cross.addLine(to: CGPoint(x: center.x, y: center.y + side / 2))
                    context.stroke(
                        cross,
                        with: .color(.white.opacity(0.18)),
                        lineWidth: 0.5
                    )
                    let point = dragPoint ?? owningPoint(in: size)
                    let radius: CGFloat = 4.5
                    context.stroke(
                        Path(ellipseIn: CGRect(
                            x: point.x - radius,
                            y: point.y - radius,
                            width: radius * 2,
                            height: radius * 2
                        )),
                        with: .color(.white),
                        lineWidth: 1.5
                    )
                }
            }
            .frame(width: side, height: side)
            .position(x: frame.midX, y: frame.midY)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragPoint = clamp(value.location, side: side)
                    }
                    .onEnded { value in
                        let point = clamp(value.location, side: side)
                        dragPoint = nil
                        let radius = side / 2
                        let temperature = Double((point.x - side / 2) / radius)
                        let tint = Double((side / 2 - point.y) / radius)
                        onCommit(temperature, tint)
                    }
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func owningPoint(in size: CGSize) -> CGPoint {
        let radius = size.width / 2
        return CGPoint(
            x: size.width / 2 + CGFloat(color.temperature) * radius,
            y: size.height / 2 - CGFloat(color.tint) * radius
        )
    }

    private func clamp(_ point: CGPoint, side: CGFloat) -> CGPoint {
        let center = CGPoint(x: side / 2, y: side / 2)
        let deltaX = point.x - center.x
        let deltaY = point.y - center.y
        let length = max(sqrt(deltaX * deltaX + deltaY * deltaY), 0.001)
        let limit = side / 2
        guard length > limit else { return point }
        return CGPoint(
            x: center.x + deltaX / length * limit,
            y: center.y + deltaY / length * limit
        )
    }
}
