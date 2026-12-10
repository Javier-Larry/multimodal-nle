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

struct ScopeView: View {
    let report: ScopeReport?
    let mode: ScopeMode

    var body: some View {
        Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(Color.black.opacity(0.55))
            )
            drawGrid(context: context, size: size)
            guard let report else {
                drawPlaceholder(context: context, size: size)
                return
            }
            switch mode {
            case .waveform:
                drawWaveform(report, context: context, size: size)
            case .vectorscope:
                drawVectorscope(report, context: context, size: size)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(EditorPalette.stroke)
        )
    }

    private func drawGrid(context: GraphicsContext, size: CGSize) {
        var path = Path()
        for step in 0...4 {
            let fraction = CGFloat(step) / 4
            let columnPosition = fraction * size.width
            let rowPosition = fraction * size.height
            path.move(to: CGPoint(x: columnPosition, y: 0))
            path.addLine(to: CGPoint(x: columnPosition, y: size.height))
            path.move(to: CGPoint(x: 0, y: rowPosition))
            path.addLine(to: CGPoint(x: size.width, y: rowPosition))
        }
        context.stroke(
            path,
            with: .color(Color.white.opacity(0.08)),
            lineWidth: 0.5
        )
    }

    private func drawPlaceholder(context: GraphicsContext, size: CGSize) {
        let text = Text(mode == .waveform ? "导入素材后显示波形" : "导入素材后显示矢量图")
            .font(.system(size: 10))
            .foregroundColor(EditorPalette.tertiaryText)
        context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
    }

    private func drawWaveform(
        _ report: ScopeReport,
        context: GraphicsContext,
        size: CGSize
    ) {
        let columnWidth = size.width / CGFloat(report.columns)
        let levelHeight = size.height / CGFloat(report.levels)
        for column in 0..<report.columns {
            for level in 0..<report.levels {
                let count = report.waveformBin(column: column, level: level)
                guard count > 0 else { continue }
                let intensity = min(Double(count) / 6, 1)
                let rect = CGRect(
                    x: CGFloat(column) * columnWidth,
                    y: size.height - CGFloat(level + 1) * levelHeight,
                    width: max(columnWidth, 1),
                    height: max(levelHeight, 1)
                )
                context.fill(
                    Path(rect),
                    with: .color(
                        Color(red: 0.45, green: 1, blue: 0.65)
                            .opacity(0.25 + intensity * 0.75)
                    )
                )
            }
        }
    }

    private func drawVectorscope(
        _ report: ScopeReport,
        context: GraphicsContext,
        size: CGSize
    ) {
        let side = min(size.width, size.height)
        let origin = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = side * 0.44
        context.stroke(
            Path(ellipseIn: CGRect(
                x: origin.x - radius,
                y: origin.y - radius,
                width: radius * 2,
                height: radius * 2
            )),
            with: .color(Color.white.opacity(0.14)),
            lineWidth: 0.5
        )
        var cross = Path()
        cross.move(to: CGPoint(x: origin.x - radius, y: origin.y))
        cross.addLine(to: CGPoint(x: origin.x + radius, y: origin.y))
        cross.move(to: CGPoint(x: origin.x, y: origin.y - radius))
        cross.addLine(to: CGPoint(x: origin.x, y: origin.y + radius))
        context.stroke(cross, with: .color(Color.white.opacity(0.1)), lineWidth: 0.5)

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
                        Color(red: 1, green: 0.55, blue: 0.25)
                            .opacity(0.2 + intensity * 0.8)
                    )
                )
            }
        }
    }
}
