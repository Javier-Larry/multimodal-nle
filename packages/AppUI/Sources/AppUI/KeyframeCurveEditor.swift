// Curve math uses the conventional x/y pair for chart coordinates.
// swiftlint:disable identifier_name

import SwiftUI
import TimelineCore

/// Draggable keyframe curve. X is clip-local time, Y is the property value.
struct KeyframeCurveEditor: View {
    let track: TransformTrack
    let duration: Double
    let valueRange: ClosedRange<Double>
    let playhead: Double
    @Binding var selectedIndex: Int?
    let onChange: (Int, RationalTime, Double) -> Void

    @State private var draft: DraftPoint?

    private struct DraftPoint {
        let index: Int
        var seconds: Double
        var value: Double
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let inset = chartRect(size: size)
            ZStack {
                grid(inset: inset, size: size)
                curve(inset: inset)
                playheadLine(inset: inset)
                ForEach(track.keyframes.indices, id: \.self) { index in
                    pointView(index: index, inset: inset)
                }
            }
            .coordinateSpace(name: "keyframe-curve")
        }
        .frame(height: 150)
        .instrumentSurface(.monitor, cornerRadius: 7)
        .onChange(of: track.keyframes.count) { _, _ in
            if let selectedIndex,
               !track.keyframes.indices.contains(selectedIndex) {
                self.selectedIndex = nil
            }
        }
    }

    // swiftlint:disable:next function_body_length
    private func grid(inset: CGRect, size: CGSize) -> some View {
        Canvas { context, _ in
            var path = Path()
            for step in 0...4 {
                let fraction = CGFloat(step) / 4
                let y = inset.minY + fraction * inset.height
                path.move(to: CGPoint(x: inset.minX, y: y))
                path.addLine(to: CGPoint(x: inset.maxX, y: y))
                let x = inset.minX + fraction * inset.width
                path.move(to: CGPoint(x: x, y: inset.minY))
                path.addLine(to: CGPoint(x: x, y: inset.maxY))
            }
            context.stroke(
                path,
                with: .color(InstrumentColor.bone.color(opacity: 0.075)),
                lineWidth: 0.5
            )
            var ticks = Path()
            for step in 0...20 {
                let fraction = CGFloat(step) / 20
                let x = inset.minX + fraction * inset.width
                let length: CGFloat = step % 5 == 0 ? 4 : 2
                ticks.move(to: CGPoint(x: x, y: inset.maxY))
                ticks.addLine(to: CGPoint(x: x, y: inset.maxY - length))
            }
            context.stroke(
                ticks,
                with: .color(InstrumentColor.linen.color(opacity: 0.3)),
                lineWidth: 0.5
            )
            context.stroke(
                Path(inset),
                with: .color(InstrumentColor.edgeLight.color(opacity: 0.42)),
                lineWidth: 0.75
            )
            let tickFont = Font.system(size: 9, weight: .medium, design: .monospaced)
            context.draw(
                Text(String(format: "%.2f", valueRange.upperBound))
                    .font(tickFont)
                    .foregroundColor(InstrumentColor.smoke.color),
                at: CGPoint(x: inset.minX + 16, y: inset.minY + 7)
            )
            context.draw(
                Text(String(format: "%.2f", valueRange.lowerBound))
                    .font(tickFont)
                    .foregroundColor(InstrumentColor.smoke.color),
                at: CGPoint(x: inset.minX + 16, y: inset.maxY - 7)
            )
            context.draw(
                Text(String(format: "%.2fs", duration))
                    .font(tickFont)
                    .foregroundColor(InstrumentColor.smoke.color),
                at: CGPoint(x: inset.maxX - 20, y: inset.maxY - 7)
            )
        }
    }

    private func curve(inset: CGRect) -> some View {
        Canvas { context, _ in
            guard !track.keyframes.isEmpty else { return }
            var path = Path()
            for (index, keyframe) in track.keyframes.enumerated() {
                let point = position(for: keyframe, inset: inset, index: index)
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            context.stroke(
                path,
                with: .color(InstrumentColor.mercury.color),
                lineWidth: 1.5
            )
        }
    }

    private func playheadLine(inset: CGRect) -> some View {
        let fraction = duration > 0 ? min(max(playhead / duration, 0), 1) : 0
        let x = inset.minX + CGFloat(fraction) * inset.width
        return Path { path in
            path.move(to: CGPoint(x: x, y: inset.minY))
            path.addLine(to: CGPoint(x: x, y: inset.maxY))
        }
        .stroke(InstrumentColor.cadmium.color.opacity(0.85), lineWidth: 1)
    }

    private func pointView(index: Int, inset: CGRect) -> some View {
        let keyframe = track.keyframes[index]
        let point = draft?.index == index
            ? position(
                seconds: draft?.seconds ?? 0,
                value: draft?.value ?? 0,
                inset: inset
            )
            : position(for: keyframe, inset: inset, index: index)
        return Circle()
            .fill(
                selectedIndex == index
                    ? InstrumentColor.cadmium.color
                    : InstrumentColor.bone.color
            )
            .overlay(
                Circle().stroke(
                    selectedIndex == index
                        ? InstrumentColor.bone.color
                        : InstrumentColor.mercury.color,
                    lineWidth: 1.5
                )
            )
            .frame(width: 9, height: 9)
            .position(point)
            .onTapGesture {
                selectedIndex = index
            }
            .gesture(
                DragGesture(coordinateSpace: .named("keyframe-curve"))
                    .onChanged { drag in
                        draft = DraftPoint(
                            index: index,
                            seconds: seconds(atX: drag.location.x, inset: inset),
                            value: value(atY: drag.location.y, inset: inset)
                        )
                    }
                    .onEnded { drag in
                        let seconds = seconds(atX: drag.location.x, inset: inset)
                        let updated = value(atY: drag.location.y, inset: inset)
                        draft = nil
                        let time = (try? RationalTime(
                            num: Int64((seconds * 600).rounded()),
                            den: 600
                        )) ?? keyframe.time
                        onChange(index, time, updated)
                    }
            )
    }

    private func chartRect(size: CGSize) -> CGRect {
        CGRect(
            x: 8,
            y: 8,
            width: max(size.width - 16, 10),
            height: max(size.height - 16, 10)
        )
    }

    private func position(
        for keyframe: TransformKeyframe,
        inset: CGRect,
        index: Int
    ) -> CGPoint {
        position(
            seconds: Double(keyframe.time.num) / Double(keyframe.time.den),
            value: keyframe.value,
            inset: inset
        )
    }

    private func position(
        seconds: Double,
        value: Double,
        inset: CGRect
    ) -> CGPoint {
        let timeFraction = duration > 0 ? min(max(seconds / duration, 0), 1) : 0
        let span = valueRange.upperBound - valueRange.lowerBound
        let valueFraction = span > 0
            ? min(max((value - valueRange.lowerBound) / span, 0), 1)
            : 0
        return CGPoint(
            x: inset.minX + CGFloat(timeFraction) * inset.width,
            y: inset.maxY - CGFloat(valueFraction) * inset.height
        )
    }

    private func seconds(atX x: CGFloat, inset: CGRect) -> Double {
        let fraction = min(max((x - inset.minX) / inset.width, 0), 1)
        return Double(fraction) * max(duration, 0)
    }

    private func value(atY y: CGFloat, inset: CGRect) -> Double {
        let fraction = min(max((inset.maxY - y) / inset.height, 0), 1)
        return valueRange.lowerBound
            + Double(fraction) * (valueRange.upperBound - valueRange.lowerBound)
    }
}

// swiftlint:enable identifier_name
