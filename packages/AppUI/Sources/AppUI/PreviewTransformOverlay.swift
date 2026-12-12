import SwiftUI
import TimelineCore

/// CapCut-style direct manipulation: drag the box to move, corners to scale,
/// the top handle to rotate. One gesture produces one undo entry.
struct PreviewTransformOverlay: View {
    @ObservedObject var model: TimelineDemoModel
    let clip: Clip

    @State private var draft: ClipTransform?
    @State private var startTransform: ClipTransform?

    private var transform: ClipTransform {
        draft ?? clip.transform
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let frame = displayFrame(in: size)
            let corners = cornerPoints(frame: frame)
            ZStack {
                if abs(transform.positionX) < 0.02 {
                    guideLine(
                        from: CGPoint(x: size.width / 2, y: 0),
                        to: CGPoint(x: size.width / 2, y: size.height)
                    )
                }
                if abs(transform.positionY) < 0.02 {
                    guideLine(
                        from: CGPoint(x: 0, y: size.height / 2),
                        to: CGPoint(x: size.width, y: size.height / 2)
                    )
                }
                RoundedRectangle(cornerRadius: 2)
                    .stroke(EditorPalette.accent, lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .rotationEffect(.degrees(transform.rotationDegrees))
                    .position(x: frame.midX, y: frame.midY)
                    .gesture(moveGesture(size: size))
                rotationHandle(frame: frame)
                    .gesture(rotateGesture(size: size, center: frame.center))
                ForEach(cornerPoints(frame: frame).indices, id: \.self) { index in
                    handle(at: corners[index])
                        .gesture(scaleGesture(size: size, center: frame.center))
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "preview")
            .overlay(alignment: .topLeading) {
                Text("拖动移动 · 角缩放 · 顶部旋转")
                    .font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(Color.black.opacity(0.5))
                    )
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(8)
            }
        }
        .onChange(of: clip.id) { _, _ in
            draft = nil
            startTransform = nil
        }
    }

    private func guideLine(from start: CGPoint, to end: CGPoint) -> some View {
        Path { path in
            path.move(to: start)
            path.addLine(to: end)
        }
        .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 0.5, dash: [4]))
    }

    private func handle(at point: CGPoint) -> some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: 9, height: 9)
            Circle()
                .stroke(EditorPalette.accent, lineWidth: 2)
                .frame(width: 11, height: 11)
        }
        .position(point)
    }

    private func rotationHandle(frame: CGRect) -> some View {
        let radians = transform.rotationDegrees * .pi / 180
        let preferred = frame.height / 2 + 24
        let available = max(frame.midY - 16, 10)
        let distance = min(preferred, available)
        let point = CGPoint(
            x: frame.midX - sin(radians) * distance,
            y: frame.midY - cos(radians) * distance
        )
        return VStack(spacing: 0) {
            Circle()
                .fill(EditorPalette.accent)
                .frame(width: 10, height: 10)
            Rectangle()
                .fill(EditorPalette.accent)
                .frame(width: 1, height: 16)
        }
        .position(point)
    }

    private func moveGesture(size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let base = begin(from: clip.transform)
                var updated = base
                updated.positionX = clamp(
                    base.positionX + Double(value.translation.width / size.width),
                    -1,
                    1
                )
                updated.positionY = clamp(
                    base.positionY + Double(value.translation.height / size.height),
                    -1,
                    1
                )
                draft = updated
            }
            .onEnded { _ in commit() }
    }

    private func scaleGesture(size: CGSize, center: CGPoint) -> some Gesture {
        DragGesture(coordinateSpace: .named("preview"))
            .onChanged { value in
                let base = begin(from: clip.transform)
                let startDistance = max(
                    distance(from: center, to: value.startLocation),
                    1
                )
                let currentDistance = max(
                    distance(from: center, to: value.location),
                    1
                )
                var updated = base
                updated.scale = clamp(
                    base.scale * Double(currentDistance / startDistance),
                    0.1,
                    3
                )
                draft = updated
            }
            .onEnded { _ in commit() }
    }

    private func rotateGesture(size: CGSize, center: CGPoint) -> some Gesture {
        DragGesture(coordinateSpace: .named("preview"))
            .onChanged { value in
                let base = begin(from: clip.transform)
                let startAngle = angle(from: center, to: value.startLocation)
                let currentAngle = angle(from: center, to: value.location)
                let delta = (currentAngle - startAngle) * 180 / .pi
                var updated = base
                updated.rotationDegrees = normalize(base.rotationDegrees + delta)
                draft = updated
            }
            .onEnded { _ in commit() }
    }

    private func begin(from transform: ClipTransform) -> ClipTransform {
        if let startTransform {
            return startTransform
        }
        startTransform = transform
        return transform
    }

    private func commit() {
        if let draft {
            model.setSelectedClipTransform(draft)
        }
        draft = nil
        startTransform = nil
    }

    private func displayFrame(in size: CGSize) -> CGRect {
        let padding: CGFloat = 12
        let available = CGSize(
            width: max(size.width - padding * 2, 10),
            height: max(size.height - padding * 2, 10)
        )
        let fit = min(available.width / (16 / 9), available.height)
        let width = fit * 16 / 9 * CGFloat(transform.scale)
        let height = fit * CGFloat(transform.scale)
        return CGRect(
            x: size.width / 2
                + CGFloat(transform.positionX) * size.width
                - width / 2,
            y: size.height / 2
                + CGFloat(transform.positionY) * size.height
                - height / 2,
            width: width,
            height: height
        )
    }

    private func cornerPoints(frame: CGRect) -> [CGPoint] {
        let radians = transform.rotationDegrees * .pi / 180
        let halfWidth = frame.width / 2
        let halfHeight = frame.height / 2
        return [
            CGPoint(x: -halfWidth, y: -halfHeight),
            CGPoint(x: halfWidth, y: -halfHeight),
            CGPoint(x: halfWidth, y: halfHeight),
            CGPoint(x: -halfWidth, y: halfHeight)
        ].map { corner in
            CGPoint(
                x: frame.midX + corner.x * cos(radians) - corner.y * sin(radians),
                y: frame.midY + corner.x * sin(radians) + corner.y * cos(radians)
            )
        }
    }

    private func distance(from start: CGPoint, to end: CGPoint) -> CGFloat {
        hypot(end.x - start.x, end.y - start.y)
    }

    private func angle(from start: CGPoint, to end: CGPoint) -> CGFloat {
        atan2(end.y - start.y, end.x - start.x)
    }

    private func normalize(_ degrees: Double) -> Double {
        var value = degrees
        while value > 180 { value -= 360 }
        while value < -180 { value += 360 }
        return value
    }

    private func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
