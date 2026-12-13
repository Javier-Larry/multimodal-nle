import SwiftUI
import TimelineCore

extension ClipMask: Identifiable {}

/// Editable mask shape: drag vertices and their cubic handles on a 16:9 canvas.
/// Nothing is committed until “应用”; Cancel leaves the clip untouched.
struct MaskShapeEditor: View { // swiftlint:disable:this type_body_length
    let mask: ClipMask
    let onApply: (ClipMask) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var points: [DraftPoint]
    @State private var selected: Int?
    @State private var drag: DragTarget?

    private enum DragTarget: Equatable {
        case vertex(Int)
        case inHandle(Int)
        case outHandle(Int)
    }

    private struct DraftPoint {
        var positionX: Double
        var positionY: Double
        var inHandle: CGPoint?
        var outHandle: CGPoint?
    }

    init(mask: ClipMask, onApply: @escaping (ClipMask) -> Void) {
        self.mask = mask
        self.onApply = onApply
        _points = State(initialValue: mask.points.map { point in
            DraftPoint(
                positionX: point.x,
                positionY: point.y,
                inHandle: point.inHandle.map {
                    CGPoint(x: $0.dx, y: $0.dy)
                },
                outHandle: point.outHandle.map {
                    CGPoint(x: $0.dx, y: $0.dy)
                }
            )
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("拖动白点改形状；选中顶点后可拖动两个手柄。")
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.secondaryText)
            GeometryReader { geometry in
                Canvas { context, size in
                    let frame = aspectRect(size)
                    context.stroke(
                        Path(frame),
                        with: .color(EditorPalette.stroke),
                        lineWidth: 1
                    )
                    drawCurve(context: &context, frame: frame)
                    drawHandles(context: &context, frame: frame)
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
                        .onEnded { _ in drag = nil }
                )
            }
            .background(Color.black.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("生成手柄") {
                    generateHandles()
                }
                Button("清空手柄") {
                    for index in points.indices {
                        points[index].inHandle = nil
                        points[index].outHandle = nil
                    }
                }
                Spacer()
                Button("取消") {
                    dismiss()
                }
                Button("应用") {
                    apply()
                }
                .buttonStyle(.borderedProminent)
                .tint(EditorPalette.accent)
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(minWidth: 560, minHeight: 430)
        .background(EditorPalette.panel)
    }

    private func aspectRect(_ size: CGSize) -> CGRect {
        let fit = min(size.width / (16 / 9), size.height)
        return CGRect(
            x: (size.width - fit * 16 / 9) / 2,
            y: (size.height - fit) / 2,
            width: fit * 16 / 9,
            height: fit
        )
    }

    private func point(
        _ value: DraftPoint,
        frame: CGRect
    ) -> CGPoint {
        CGPoint(
            x: frame.minX + value.positionX * frame.width,
            y: frame.minY + value.positionY * frame.height
        )
    }

    private func drawCurve(
        context: inout GraphicsContext,
        frame: CGRect
    ) {
        let path = Path { path in
            for index in points.indices {
                let current = point(points[index], frame: frame)
                if index == points.startIndex {
                    path.move(to: current)
                } else {
                    path.addLine(to: current)
                }
            }
            path.closeSubpath()
        }
        context.stroke(
            path,
            with: .color(EditorPalette.accent),
            lineWidth: 1.5
        )
        for index in points.indices {
            let center = point(points[index], frame: frame)
            let selectedColor = selected == index
                ? Color.yellow
                : Color.white
            context.fill(
                Path(ellipseIn: CGRect(
                    x: center.x - 5,
                    y: center.y - 5,
                    width: 10,
                    height: 10
                )),
                with: .color(selectedColor)
            )
        }
    }

    private func drawHandles(
        context: inout GraphicsContext,
        frame: CGRect
    ) {
        guard let selected, points.indices.contains(selected) else { return }
        let base = point(points[selected], frame: frame)
        let handles = [
            (points[selected].inHandle, Color.cyan),
            (points[selected].outHandle, Color.orange)
        ]
        for (handle, color) in handles {
            guard let handle else { continue }
            let end = CGPoint(
                x: base.x + handle.x * frame.width,
                y: base.y + handle.y * frame.height
            )
            var line = Path()
            line.move(to: base)
            line.addLine(to: end)
            context.stroke(line, with: .color(color.opacity(0.7)), lineWidth: 1)
            context.fill(
                Path(ellipseIn: CGRect(
                    x: end.x - 4,
                    y: end.y - 4,
                    width: 8,
                    height: 8
                )),
                with: .color(color)
            )
        }
    }

    private func update(location: CGPoint, size: CGSize) {
        let frame = aspectRect(size)
        guard frame.contains(location) else { return }
        let normalized = CGPoint(
            x: (location.x - frame.minX) / frame.width,
            y: (location.y - frame.minY) / frame.height
        )
        if drag == nil {
            drag = hitTest(normalized)
            if case let .vertex(index) = drag {
                selected = index
            }
        }
        switch drag {
        case let .vertex(index):
            points[index].positionX = min(max(normalized.x, 0), 1)
            points[index].positionY = min(max(normalized.y, 0), 1)
        case let .inHandle(index):
            let base = CGPoint(
                x: points[index].positionX,
                y: points[index].positionY
            )
            points[index].inHandle = CGPoint(
                x: min(max(normalized.x - base.x, -0.5), 0.5),
                y: min(max(normalized.y - base.y, -0.5), 0.5)
            )
        case let .outHandle(index):
            let base = CGPoint(
                x: points[index].positionX,
                y: points[index].positionY
            )
            points[index].outHandle = CGPoint(
                x: min(max(normalized.x - base.x, -0.5), 0.5),
                y: min(max(normalized.y - base.y, -0.5), 0.5)
            )
        case .none:
            break
        }
    }

    private func hitTest(_ location: CGPoint) -> DragTarget? {
        let radius = 0.035
        if let selected, points.indices.contains(selected) {
            if let handle = points[selected].inHandle,
               distance(location, handle, points[selected]) < radius {
                return .inHandle(selected)
            }
            if let handle = points[selected].outHandle,
               distance(location, handle, points[selected]) < radius {
                return .outHandle(selected)
            }
        }
        for index in points.indices {
            let point = points[index]
            if hypot(
                location.x - point.positionX,
                location.y - point.positionY
            ) < radius {
                return .vertex(index)
            }
        }
        return nil
    }

    private func distance(
        _ location: CGPoint,
        _ handle: CGPoint,
        _ point: DraftPoint
    ) -> Double {
        hypot(
            location.x - (point.positionX + handle.x),
            location.y - (point.positionY + handle.y)
        )
    }

    private func generateHandles() {
        guard points.count > 1 else { return }
        for index in points.indices {
            let previous = points[(index + points.count - 1) % points.count]
            let current = points[index]
            let next = points[(index + 1) % points.count]
            points[index].inHandle = CGPoint(
                x: (previous.positionX - current.positionX) * 0.2,
                y: (previous.positionY - current.positionY) * 0.2
            )
            points[index].outHandle = CGPoint(
                x: (next.positionX - current.positionX) * 0.2,
                y: (next.positionY - current.positionY) * 0.2
            )
        }
    }

    private func apply() {
        let maskPoints = points.compactMap { point -> MaskPoint? in
            let inHandle = point.inHandle.flatMap {
                try? MaskHandle(dx: $0.x, dy: $0.y)
            }
            let outHandle = point.outHandle.flatMap {
                try? MaskHandle(dx: $0.x, dy: $0.y)
            }
            return try? MaskPoint(
                x: point.positionX,
                y: point.positionY,
                inHandle: inHandle,
                outHandle: outHandle
            )
        }
        guard let updated = try? ClipMask(
            id: mask.id,
            points: maskPoints,
            feather: mask.feather,
            isInverted: mask.isInverted,
            smoothing: mask.smoothing
        ) else {
            return
        }
        onApply(updated)
        dismiss()
    }
}
