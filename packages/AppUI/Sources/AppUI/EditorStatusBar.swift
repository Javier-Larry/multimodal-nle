import SwiftUI

/// Thin calibration strip between the workspace and the page rail. It reports
/// real state only: one status lamp/message, export progress while running and
/// the selected clip readout.
struct EditorStatusBar: View {
    @ObservedObject var model: TimelineDemoModel

    private var statusTint: InstrumentRGB {
        model.statusIsError ? InstrumentColor.danger : InstrumentColor.success
    }

    var body: some View {
        HStack(spacing: 8) {
            InstrumentLamp(color: statusTint, isOn: true, size: 6)
            Text(model.statusMessage)
                .font(InstrumentTypography.caption)
                .foregroundStyle(
                    model.statusIsError
                        ? InstrumentColor.danger.color
                        : InstrumentColor.linen.color
                )
                .lineLimit(1)
                .help(model.statusMessage)
            Spacer(minLength: 12)
            if model.isExporting {
                HStack(spacing: 5) {
                    InstrumentLamp(
                        color: InstrumentColor.cadmium,
                        isOn: true,
                        size: 5
                    )
                    Text("导出 \(Int(model.exportProgress * 100))%")
                        .font(InstrumentTypography.readout)
                        .foregroundStyle(InstrumentColor.cadmium.color)
                        .monospacedDigit()
                }
                .help("导出进度")
            }
            Rectangle()
                .fill(InstrumentColor.edgeLight.color(opacity: 0.35))
                .frame(width: 1, height: 12)
                .accessibilityHidden(true)
            Text(model.selectedClipDescription)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.linen.color)
                .lineLimit(1)
                .help(model.selectedClipDescription)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background {
            InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 0)
        }
    }
}
