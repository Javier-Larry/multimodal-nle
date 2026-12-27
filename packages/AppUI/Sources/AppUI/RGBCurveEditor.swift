// swiftlint:disable inclusive_language
import SwiftUI
import TimelineCore

/// Minimal four-channel tone-curve editor: click to add a control point, drag
/// to move it. Points are piecewise linear, matching the L1 evaluation.
struct RGBCurveEditor: View {
    let curves: ClipColorCurves?
    let clipID: ClipID
    let onChange: (ClipColorCurves?) -> Void

    @State private var channel = 0
    @State private var master: [CGPoint] = []
    @State private var red: [CGPoint] = []
    @State private var green: [CGPoint] = []
    @State private var blue: [CGPoint] = []
    @State private var draggingIndex: Int?
    @State private var isDragging = false

    init(
        curves: ClipColorCurves?,
        clipID: ClipID,
        onChange: @escaping (ClipColorCurves?) -> Void
    ) {
        self.curves = curves
        self.clipID = clipID
        self.onChange = onChange
        _master = State(initialValue: Self.points(from: curves?.master))
        _red = State(initialValue: Self.points(from: curves?.red))
        _green = State(initialValue: Self.points(from: curves?.green))
        _blue = State(initialValue: Self.points(from: curves?.blue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("通道", selection: $channel) {
                Text("主").tag(0)
                Text("R").tag(1)
                Text("G").tag(2)
                Text("B").tag(3)
            }
            .pickerStyle(.segmented)
            .controlSize(.mini)
            .tint(InstrumentColor.mercury.color)

            GeometryReader { geometry in
                ZStack {
                    InstrumentSurfaceBackground(kind: .monitor, cornerRadius: 6)
                    grid
                    curvePath(size: geometry.size)
                        .stroke(InstrumentColor.mercury.color, lineWidth: 1.5)
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        Circle()
                            .fill(
                                index == draggingIndex
                                    ? InstrumentColor.cadmium.color
                                    : InstrumentColor.bone.color
                            )
                            .overlay(
                                Circle().stroke(
                                    InstrumentColor.recess.color.opacity(0.85),
                                    lineWidth: 1
                                )
                            )
                            .frame(width: 8, height: 8)
                            .position(
                                x: point.x * geometry.size.width,
                                y: (1 - point.y) * geometry.size.height
                            )
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            handleDrag(location: value.location, size: geometry.size)
                        }
                        .onEnded { _ in
                            draggingIndex = nil
                            isDragging = false
                            commit()
                        }
                )
            }
            .frame(height: 130)

            HStack {
                Text("点空白处添加控制点，拖动调整")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("清除曲线") {
                    master = []
                    red = []
                    green = []
                    blue = []
                    commit()
                }
                .controlSize(.mini)
                .disabled(curves == nil)
            }
        }
        .onChange(of: clipID) { _, _ in load() }
        .onChange(of: curves) { _, _ in
            if !isDragging {
                load()
            }
        }
    }

    private var points: [CGPoint] {
        switch channel {
        case 1: red
        case 2: green
        case 3: blue
        default: master
        }
    }

    private var grid: some View {
        GeometryReader { geometry in
            ZStack {
                Path { path in
                    for index in 1...3 {
                        let fraction = CGFloat(index) / 4
                        path.move(to: CGPoint(x: fraction * geometry.size.width, y: 0))
                        path.addLine(
                            to: CGPoint(x: fraction * geometry.size.width, y: geometry.size.height)
                        )
                        path.move(to: CGPoint(x: 0, y: fraction * geometry.size.height))
                        path.addLine(
                            to: CGPoint(x: geometry.size.width, y: fraction * geometry.size.height)
                        )
                    }
                }
                .stroke(InstrumentColor.bone.color(opacity: 0.08), lineWidth: 0.5)
                // Identity reference: a tone curve with no correction runs corner to corner.
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geometry.size.height))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: 0))
                }
                .stroke(
                    InstrumentColor.bone.color(opacity: 0.13),
                    style: StrokeStyle(lineWidth: 0.5, dash: [3, 3])
                )
            }
        }
    }

    private func curvePath(size: CGSize) -> Path {
        let current = points.isEmpty
            ? [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]
            : points
        return Path { path in
            for (index, point) in current.enumerated() {
                let location = CGPoint(
                    x: point.x * size.width,
                    y: (1 - point.y) * size.height
                )
                if index == 0 {
                    path.move(to: location)
                } else {
                    path.addLine(to: location)
                }
            }
        }
    }

    private func handleDrag(location: CGPoint, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let normalized = CGPoint(
            x: min(max(Double(location.x / size.width), 0), 1),
            y: min(max(1 - Double(location.y / size.height), 0), 1)
        )
        isDragging = true
        var current = points
        if draggingIndex == nil {
            if let nearest = current.enumerated().min(by: { lhs, rhs in
                distance(lhs.element, normalized) < distance(rhs.element, normalized)
            }), distance(nearest.element, normalized) < 0.07 {
                draggingIndex = nearest.offset
            } else {
                if current.isEmpty {
                    current = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]
                }
                let inserted = CGPoint(
                    x: min(max(normalized.x, 0.011), 0.989),
                    y: normalized.y
                )
                let index = current.firstIndex(where: { $0.x > inserted.x }) ?? current.count
                current.insert(inserted, at: index)
                draggingIndex = index
            }
        }
        guard let index = draggingIndex, index < current.count else { return }
        let lower = index > 0 ? current[index - 1].x + 0.01 : 0.0
        let upper = index + 1 < current.count ? current[index + 1].x - 0.01 : 1.0
        let clampedX = min(max(normalized.x, lower), max(lower, upper))
        current[index] = CGPoint(x: clampedX, y: normalized.y)
        store(current)
    }

    private func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        hypot(Double(lhs.x - rhs.x), Double(lhs.y - rhs.y))
    }

    private func store(_ updated: [CGPoint]) {
        switch channel {
        case 1: red = updated
        case 2: green = updated
        case 3: blue = updated
        default: master = updated
        }
    }

    private func commit() {
        guard
            let result = try? ClipColorCurves(
                master: try model(master),
                red: try model(red),
                green: try model(green),
                blue: try model(blue)
            )
        else {
            return
        }
        onChange(result.isIdentity ? nil : result)
    }

    private func model(_ points: [CGPoint]) throws -> [ColorCurvePoint] {
        try points.map { point in
            try ColorCurvePoint(x: Double(point.x), y: Double(point.y))
        }
    }

    private func load() {
        master = Self.points(from: curves?.master)
        red = Self.points(from: curves?.red)
        green = Self.points(from: curves?.green)
        blue = Self.points(from: curves?.blue)
    }

    private static func points(from curve: [ColorCurvePoint]?) -> [CGPoint] {
        guard let curve, !curve.isEmpty else {
            return []
        }
        return curve.map { CGPoint(x: $0.x, y: $0.y) }
    }
}

// swiftlint:enable inclusive_language
