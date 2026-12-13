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
                    with: .color(EditorPalette.accent),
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
                    context.fill(dot, with: .color(.white))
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
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.black.opacity(0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(EditorPalette.stroke)
                )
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
