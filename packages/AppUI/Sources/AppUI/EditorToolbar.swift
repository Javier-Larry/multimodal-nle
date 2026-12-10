import SwiftUI

struct EditorToolbar: View {
    @ObservedObject var model: TimelineDemoModel
    let onImport: () -> Void
    let onBrowseProjects: () -> Void
    let onSave: () -> Void
    let onSaveAs: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.projectURL?.lastPathComponent ?? "Multimodal NLE")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(model.projectSummary)
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.secondaryText)
            }
            Spacer()
            if model.isExporting {
                ProgressView(value: model.exportProgress)
                    .progressViewStyle(.linear)
                    .frame(width: 100)
                Text("\(Int(model.exportProgress * 100))%")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(EditorPalette.secondaryText)
            }
            Menu("工程") {
                Button("浏览工程…", action: onBrowseProjects)
                Divider()
                Button("保存", action: onSave)
                Button("另存为…", action: onSaveAs)
            }
            Button("导入", action: onImport)
            Button("交付") {
                model.page = .deliver
            }
            Divider().frame(height: 16)
            Button("撤销") { model.undo() }
                .disabled(!model.canUndo)
                .keyboardShortcut("z", modifiers: .command)
            Button("重做") { model.redo() }
                .disabled(!model.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            Button {
                model.page = .edit
                model.showsAssistant.toggle()
            } label: {
                Image(systemName: "sparkles")
                    .foregroundStyle(
                        model.showsAssistant
                            ? EditorPalette.accent
                            : Color.white.opacity(0.65)
                    )
            }
            .buttonStyle(.borderless)
            .help("AI 助手")
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}
