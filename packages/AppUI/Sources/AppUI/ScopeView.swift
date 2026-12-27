// swiftlint:disable file_length
import RenderPipeline
import SwiftUI

enum ScopeMode: String, CaseIterable, Identifiable {
    case waveform
    case vectorscope

    var id: String { rawValue }

    var title: String {
        switch self {
        case .waveform:
            "波形"
        case .vectorscope:
            "矢量图"
        }
    }
}

/// Real analyzer bins drawn on near-black calibration glass. The graticule is
/// lab marking only; every trace pixel comes from `ScopeReport`, and an empty
/// report shows the grid plus a hint instead of a synthetic trace.
struct ScopeView: View {
    let report: ScopeReport?
    let mode: ScopeMode

    private let cornerRadius = InstrumentMetric.radiusControl

    var body: some View {
        ZStack {
            Canvas { context, size in
                drawGraticule(context: context, size: size)
                guard let report else { return }
                switch mode {
                case .waveform:
                    drawWaveform(report, context: context, size: size)
                case .vectorscope:
                    drawVectorscope(report, context: context, size: size)
                }
            }
            if report == nil {
                placeholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .instrumentSurface(.monitor, cornerRadius: cornerRadius)
        .clipShape(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    private var placeholder: some View {
        VStack(spacing: 5) {
            Text(mode == .waveform ? "导入素材后显示波形" : "导入素材后显示矢量图")
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.linen.color)
            Text(mode == .waveform ? "LUMA WAVEFORM" : "CB / CR VECTORSCOPE")
                .font(InstrumentTypography.mono(9, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(InstrumentColor.phosphor.color(opacity: 0.66))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
            .fill(InstrumentColor.glassDeep.color.opacity(0.88))
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
            .strokeBorder(
                InstrumentColor.edgeLight.color(opacity: 0.35),
                lineWidth: 1
            )
        }
        .padding(12)
    }
}

// MARK: - Graticule and traces

private extension ScopeView {
    func drawGraticule(context: GraphicsContext, size: CGSize) {
        switch mode {
        case .waveform:
            drawWaveformGraticule(context: context, size: size)
        case .vectorscope:
            drawVectorscopeGraticule(context: context, size: size)
        }
    }

    // MARK: Waveform

    /// Leaves a narrow left gutter for the luma scale and small margins for
    /// edge ticks so the calibrations never sit on top of the trace.
    func waveformPlot(in size: CGSize) -> CGRect {
        let left: CGFloat = 32
        let right: CGFloat = 8
        let top: CGFloat = 12
        let bottom: CGFloat = 10
        return CGRect(
            x: left,
            y: top,
            width: max(size.width - left - right, 1),
            height: max(size.height - top - bottom, 1)
        )
    }

    func drawWaveformGraticule(
        context: GraphicsContext,
        size: CGSize
    ) {
        let plot = waveformPlot(in: size)
        drawWaveformGrid(context: context, plot: plot)
        drawWaveformFrame(context: context, plot: plot)
        drawWaveformLabels(context: context, plot: plot)
    }

    func drawWaveformGrid(
        context: GraphicsContext,
        plot: CGRect
    ) {
        var minor = Path()
        var major = Path()
        for step in 0...8 {
            let fraction = CGFloat(step) / 8
            let lineY = plot.maxY - fraction * plot.height
            var horizontal = Path()
            horizontal.move(to: CGPoint(x: plot.minX, y: lineY))
            horizontal.addLine(to: CGPoint(x: plot.maxX, y: lineY))
            if step % 2 == 0 {
                major.addPath(horizontal)
            } else {
                minor.addPath(horizontal)
            }
            let lineX = plot.minX + fraction * plot.width
            var vertical = Path()
            vertical.move(to: CGPoint(x: lineX, y: plot.minY))
            vertical.addLine(to: CGPoint(x: lineX, y: plot.maxY))
            if step % 2 == 0 {
                major.addPath(vertical)
            } else {
                minor.addPath(vertical)
            }
        }
        context.stroke(
            minor,
            with: .color(InstrumentColor.bone.color(opacity: 0.045)),
            lineWidth: 0.5
        )
        context.stroke(
            major,
            with: .color(InstrumentColor.bone.color(opacity: 0.105)),
            lineWidth: 0.5
        )
    }

    func drawWaveformFrame(
        context: GraphicsContext,
        plot: CGRect
    ) {
        context.stroke(
            Path(plot),
            with: .color(InstrumentColor.smoke.color(opacity: 0.35)),
            lineWidth: 0.75
        )
        var ticks = Path()
        for step in 0...20 {
            let tickX = plot.minX + CGFloat(step) / 20 * plot.width
            let length: CGFloat = step % 5 == 0 ? 4 : 2
            ticks.move(to: CGPoint(x: tickX, y: plot.minY))
            ticks.addLine(to: CGPoint(x: tickX, y: plot.minY + length))
            ticks.move(to: CGPoint(x: tickX, y: plot.maxY))
            ticks.addLine(to: CGPoint(x: tickX, y: plot.maxY - length))
        }
        for step in 0...8 {
            let tickY = plot.maxY - CGFloat(step) / 8 * plot.height
            let length: CGFloat = step % 2 == 0 ? 4 : 2
            ticks.move(to: CGPoint(x: plot.minX, y: tickY))
            ticks.addLine(to: CGPoint(x: plot.minX + length, y: tickY))
            ticks.move(to: CGPoint(x: plot.maxX, y: tickY))
            ticks.addLine(to: CGPoint(x: plot.maxX - length, y: tickY))
        }
        context.stroke(
            ticks,
            with: .color(InstrumentColor.linen.color(opacity: 0.42)),
            lineWidth: 0.75
        )
    }

    func drawWaveformLabels(
        context: GraphicsContext,
        plot: CGRect
    ) {
        for step in 0...4 {
            let fraction = CGFloat(step) / 4
            let labelY = plot.maxY - fraction * plot.height
            context.draw(
                Text(String(step * 25))
                    .font(InstrumentTypography.mono(9, weight: .medium))
                    .foregroundStyle(InstrumentColor.smoke.color),
                at: CGPoint(x: plot.minX - 6, y: labelY),
                anchor: .trailing
            )
        }
    }

    func drawWaveform(
        _ report: ScopeReport,
        context: GraphicsContext,
        size: CGSize
    ) {
        let plot = waveformPlot(in: size)
        context.drawLayer { layer in
            layer.clip(to: Path(plot))
            fillWaveformBins(report, into: &layer, plot: plot)
        }
    }

    func fillWaveformBins(
        _ report: ScopeReport,
        into layer: inout GraphicsContext,
        plot: CGRect
    ) {
        let columnWidth = plot.width / CGFloat(report.columns)
        let levelHeight = plot.height / CGFloat(report.levels)
        for column in 0..<report.columns {
            for level in 0..<report.levels {
                let count = report.waveformBin(column: column, level: level)
                guard count > 0 else { continue }
                let intensity = min(Double(count) / 6, 1)
                let rect = CGRect(
                    x: plot.minX + CGFloat(column) * columnWidth,
                    y: plot.maxY - CGFloat(level + 1) * levelHeight,
                    width: max(columnWidth, 1),
                    height: max(levelHeight, 1)
                )
                layer.fill(
                    Path(rect),
                    with: .color(
                        InstrumentColor.phosphor.color(
                            opacity: 0.18 + intensity * 0.82
                        )
                    )
                )
            }
        }
    }

    // MARK: Vectorscope

    /// The analyzer bins Cb/Cr over the frame; the circular graticule is a
    /// calibration overlay on that square plane, capped so Cb/Cr labels and
    /// rim ticks always stay inside the glass.
    func vectorscopeGeometry(
        in size: CGSize
    ) -> (center: CGPoint, radius: CGFloat) {
        let side = min(size.width, size.height)
        let radius = max(
            min(
                side * 0.42,
                size.height / 2 - 16,
                size.width / 2 - 24
            ),
            8
        )
        return (
            center: CGPoint(x: size.width / 2, y: size.height / 2),
            radius: radius
        )
    }

    func drawVectorscopeGraticule(
        context: GraphicsContext,
        size: CGSize
    ) {
        let geometry = vectorscopeGeometry(in: size)
        let center = geometry.center
        let radius = geometry.radius
        drawVectorscopeRings(context: context, center: center, radius: radius)
        drawVectorscopeCrosshair(
            context: context,
            center: center,
            radius: radius
        )
        drawVectorscopeRimTicks(
            context: context,
            center: center,
            radius: radius
        )
        drawVectorscopeAxisTicks(
            context: context,
            center: center,
            radius: radius
        )
        drawVectorscopePivot(context: context, center: center)
        drawVectorscopeLabels(
            context: context,
            center: center,
            radius: radius
        )
    }

    func drawVectorscopeRings(
        context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat
    ) {
        for step in 1...4 {
            let ringRadius = radius * CGFloat(step) / 4
            context.stroke(
                ringPath(center: center, radius: ringRadius),
                with: .color(
                    InstrumentColor.bone.color(
                        opacity: step == 4 ? 0.20 : 0.085
                    )
                ),
                lineWidth: step == 4 ? 0.75 : 0.5
            )
        }
    }

    func drawVectorscopeCrosshair(
        context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat
    ) {
        var cross = Path()
        cross.move(to: CGPoint(x: center.x - radius, y: center.y))
        cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: center.y - radius))
        cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        context.stroke(
            cross,
            with: .color(InstrumentColor.bone.color(opacity: 0.14)),
            lineWidth: 0.5
        )
    }

    /// 15-degree rim ticks; the top and right marks yield space to Cb/Cr.
    func drawVectorscopeRimTicks(
        context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat
    ) {
        var minorTicks = Path()
        var majorTicks = Path()
        for index in 0..<24 where index != 0 && index != 6 {
            let angle = CGFloat(index) / 24 * .pi * 2 - .pi / 2
            let direction = CGPoint(x: cos(angle), y: sin(angle))
            let isMajor = index % 2 == 0
            let inner = radius + 1
            let outer = radius + (isMajor ? 4.5 : 2.5)
            var tick = Path()
            tick.move(
                to: CGPoint(
                    x: center.x + direction.x * inner,
                    y: center.y + direction.y * inner
                )
            )
            tick.addLine(
                to: CGPoint(
                    x: center.x + direction.x * outer,
                    y: center.y + direction.y * outer
                )
            )
            if isMajor {
                majorTicks.addPath(tick)
            } else {
                minorTicks.addPath(tick)
            }
        }
        context.stroke(
            minorTicks,
            with: .color(InstrumentColor.smoke.color(opacity: 0.40)),
            lineWidth: 0.75
        )
        context.stroke(
            majorTicks,
            with: .color(InstrumentColor.linen.color(opacity: 0.55)),
            lineWidth: 1
        )
    }

    func drawVectorscopeAxisTicks(
        context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat
    ) {
        var axisTicks = Path()
        let half = radius / 2
        for sign in [-CGFloat(1), CGFloat(1)] {
            let offset = half * sign
            axisTicks.move(
                to: CGPoint(x: center.x + offset, y: center.y - 2.5)
            )
            axisTicks.addLine(
                to: CGPoint(x: center.x + offset, y: center.y + 2.5)
            )
            axisTicks.move(
                to: CGPoint(x: center.x - 2.5, y: center.y + offset)
            )
            axisTicks.addLine(
                to: CGPoint(x: center.x + 2.5, y: center.y + offset)
            )
        }
        context.stroke(
            axisTicks,
            with: .color(InstrumentColor.linen.color(opacity: 0.34)),
            lineWidth: 0.75
        )
    }

    func drawVectorscopePivot(
        context: GraphicsContext,
        center: CGPoint
    ) {
        context.fill(
            Path(
                ellipseIn: CGRect(
                    x: center.x - 1.5,
                    y: center.y - 1.5,
                    width: 3,
                    height: 3
                )
            ),
            with: .color(InstrumentColor.linen.color(opacity: 0.62))
        )
    }

    func drawVectorscopeLabels(
        context: GraphicsContext,
        center: CGPoint,
        radius: CGFloat
    ) {
        let labelFont = InstrumentTypography.mono(9, weight: .medium)
        context.draw(
            Text("Cr")
                .font(labelFont)
                .foregroundStyle(InstrumentColor.smoke.color),
            at: CGPoint(x: center.x, y: max(8, center.y - radius - 8)),
            anchor: .center
        )
        context.draw(
            Text("Cb")
                .font(labelFont)
                .foregroundStyle(InstrumentColor.smoke.color),
            at: CGPoint(x: center.x + radius + 9, y: center.y),
            anchor: .leading
        )
    }

    func drawVectorscope(
        _ report: ScopeReport,
        context: GraphicsContext,
        size: CGSize
    ) {
        let cellWidth = size.width / CGFloat(report.chromaSize)
        let cellHeight = size.height / CGFloat(report.chromaSize)
        for column in 0..<report.chromaSize {
            for row in 0..<report.chromaSize {
                let count = report.vectorscopeBin(column: column, row: row)
                guard count > 0 else { continue }
                let intensity = min(Double(count) / 5, 1)
                let rect = CGRect(
                    x: CGFloat(column) * cellWidth,
                    y: CGFloat(row) * cellHeight,
                    width: max(cellWidth, 1),
                    height: max(cellHeight, 1)
                )
                context.fill(
                    Path(rect),
                    with: .color(
                        InstrumentColor.phosphor.color(
                            opacity: 0.18 + intensity * 0.82
                        )
                    )
                )
            }
        }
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
}
