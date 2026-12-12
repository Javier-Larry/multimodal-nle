import SwiftUI

struct EditorToolbar: View {
    @ObservedObject var model: TimelineDemoModel
    let onImport: () -> Void
    let onAddText: () -> Void
    let onAddSticker: () -> Void
    let onBrowseProjects: () -> Void
    let onSave: () -> Void
    let onSaveAs: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            projectTitle
            Divider().frame(height: 18)
            EditorIconButton(icon: "square.and.arrow.down", title: "导入", action: onImport)
            EditorIconButton(icon: "textformat", title: "文字", action: onAddText)
            EditorIconButton(icon: "face.smiling", title: "贴纸", action: onAddSticker)
            EditorIconButton(
                icon: "scissors",
                title: "分割",
                shortcut: "⌘B",
                isEnabled: model.selectedClip != nil
            ) {
                model.splitSelectedClipAtPlayhead()
            }
            EditorIconButton(
                icon: "trash",
                title: "删除",
                shortcut: "⌫",
                isEnabled: model.selectedClip != nil
            ) {
                model.deleteSelectedClip()
            }
            .keyboardShortcut(.delete, modifiers: [])
            Divider().frame(height: 18)
            EditorIconButton(icon: "arrow.uturn.backward", title: "撤销") {
                model.undo()
            }
            .disabled(!model.canUndo)
            .keyboardShortcut("z", modifiers: .command)
            EditorIconButton(icon: "arrow.uturn.forward", title: "重做") {
                model.redo()
            }
            .disabled(!model.canRedo)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            EditorIconButton(icon: "bookmark", title: "标记") {
                model.addMarker(at: model.editTime)
            }
            Spacer()
            if model.isExporting {
                ProgressView(value: model.exportProgress)
                    .progressViewStyle(.linear)
                    .frame(width: 90)
                Text("\(Int(model.exportProgress * 100))%")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(EditorPalette.secondaryText)
            }
            EditorIconButton(
                icon: "questionmark.circle",
                title: "帮助",
                isActive: model.showsHelp
            ) {
                model.showsHelp.toggle()
            }
            EditorIconButton(
                icon: "sparkles",
                title: "AI",
                isActive: model.showsAssistant
            ) {
                model.page = .edit
                model.showsAssistant.toggle()
            }
            EditorProminentButton(title: "导出", icon: "square.and.arrow.up") {
                model.page = .deliver
            }
            Menu {
                Button("浏览工程…", action: onBrowseProjects)
                Divider()
                Button("保存", action: onSave)
                Button("另存为…", action: onSaveAs)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(EditorPalette.panel)
    }

    private var projectTitle: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(model.projectURL?.lastPathComponent ?? "Multimodal NLE")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Text(model.projectSummary)
                .font(.system(size: 8))
                .foregroundStyle(EditorPalette.secondaryText)
        }
        .frame(width: 160, alignment: .leading)
    }
}
