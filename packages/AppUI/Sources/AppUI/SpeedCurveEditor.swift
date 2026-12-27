import SwiftUI

/// Five-point speed curve editor. Values are speed multipliers sampled evenly
/// across the destination window; dragging a point vertically changes its
/// multiplier. The timeline compile is still ordinary clips.
struct SpeedCurveEditor: View {
    @Binding var values: [Double]

    private let minimum = 0.2
    private let maximum = 3.0

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                drawReference(context: &context, size: size)
                let path = Path { path in
                    for index in values.indices {
                        let point = point(
                            index: index,
                            value: values[index],
                            size: size
                        )
                        if index == values.startIndex {
                            path.move(to: point)
                        } else {
                            path.addLine(to: point)
                        }
                    }
                }
                context.stroke(
                    path,
                    with: .color(InstrumentColor.mercury.color),
                    lineWidth: 1.5
                )
                for index in values.indices {
                    let center = point(
                        index: index,
                        value: values[index],
                        size: size
                    )
                    let dot = Path(
                        ellipseIn: CGRect(
                            x: center.x - 3,
                            y: center.y - 3,
                            width: 6,
                            height: 6
                        )
                    )
                    context.fill(dot, with: .color(InstrumentColor.bone.color))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        update(
                            location: gesture.location,
                            size: geometry.size
                        )
                    }
            )
        }
        .frame(height: 86)
        .instrumentSurface(.monitor, cornerRadius: 6)
    }

    /// Faint 1× reference line so the five points can be read against normal
    /// speed without changing the drag coordinate mapping.
    private func drawReference(
        context: inout GraphicsContext,
        size: CGSize
    ) {
        let normalized = (1.0 - minimum) / (maximum - minimum)
        let referenceY = size.height * (1 - min(max(normalized, 0), 1))
        var line = Path()
        line.move(to: CGPoint(x: 0, y: referenceY))
        line.addLine(to: CGPoint(x: size.width, y: referenceY))
        context.stroke(
            line,
            with: .color(InstrumentColor.bone.color(opacity: 0.16)),
            style: StrokeStyle(lineWidth: 0.5, dash: [3, 3])
        )
        context.draw(
            Text("1×")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundColor(InstrumentColor.smoke.color),
            at: CGPoint(x: size.width - 14, y: referenceY - 7),
            anchor: .trailing
        )
    }

    private func point(
        index: Int,
        value: Double,
        size: CGSize
    ) -> CGPoint {
        let positionX = size.width
            * (Double(index) + 0.5) / Double(values.count)
        let normalized = (value - minimum) / (maximum - minimum)
        let positionY = size.height * (1 - min(max(normalized, 0), 1))
        return CGPoint(x: positionX, y: positionY)
    }

    private func update(location: CGPoint, size: CGSize) {
        guard !values.isEmpty else { return }
        let position = Double(location.x / max(size.width, 1))
            * Double(values.count)
        let index = min(
            max(Int(position), 0),
            values.count - 1
        )
        let normalized = 1 - Double(location.y / max(size.height, 1))
        values[index] = minimum + min(max(normalized, 0), 1)
            * (maximum - minimum)
    }
}
