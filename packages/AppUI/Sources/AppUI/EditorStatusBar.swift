import SwiftUI

struct EditorStatusBar: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.statusIsError ? Color.red : Color.green)
                .frame(width: 6, height: 6)
            Text(model.statusMessage)
                .font(.system(size: 10))
                .foregroundStyle(
                    model.statusIsError ? Color.red : Color.white.opacity(0.72)
                )
                .lineLimit(1)
            Spacer()
            if model.isExporting {
                Text("导出 \(Int(model.exportProgress * 100))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(EditorPalette.accent)
            }
            Text(model.selectedClipDescription)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(EditorPalette.secondaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}
