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
            projectIdentity
            machinedDivider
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
            machinedDivider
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
            Spacer(minLength: 8)
            if model.isExporting {
                HStack(spacing: 6) {
                    ProgressView(value: model.exportProgress)
                        .progressViewStyle(.linear)
                        .tint(EditorPalette.export)
                        .frame(width: 90)
                    Text("\(Int(model.exportProgress * 100))%")
                        .font(InstrumentTypography.readoutSmall)
                        .foregroundStyle(InstrumentColor.cadmium.color)
                        .monospacedDigit()
                        .frame(minWidth: 30, alignment: .trailing)
                }
                .help("正在导出")
            }
            EditorIconButton(
                icon: "questionmark.circle",
                title: "帮助",
                isActive: model.showsHelp
            ) {
                model.showsHelp.toggle()
            }
            EditorIconButton(
                // The system glyph is kept only for API compatibility; the
                // static Nucleus mark replaces it via `usesAgentMark`.
                icon: "sparkles",
                title: "AI",
                isActive: model.page == .assistant,
                usesAgentMark: true
            ) {
                model.page = .assistant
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
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(InstrumentColor.linen.color)
                    .frame(width: 26, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("工程：浏览、保存、另存为")
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            InstrumentSurfaceBackground(kind: .chassis, grain: true)
        }
    }

    /// Small brass nameplate anchors the strip; the project filename and
    /// summary stay real and take the stronger title step.
    private var projectIdentity: some View {
        HStack(spacing: 8) {
            InstrumentBrassPlate(cornerRadius: 4) {
                Image(systemName: "film")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 14, height: 14)
                    .padding(5)
            }
            .help("Multimodal NLE 工程")
            VStack(alignment: .leading, spacing: 1) {
                Text(model.projectURL?.lastPathComponent ?? "Multimodal NLE")
                    .font(InstrumentTypography.title)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(model.projectSummary)
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .lineLimit(1)
            }
        }
        .frame(width: 250, alignment: .leading)
    }

    private var machinedDivider: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        InstrumentColor.brassLo.color(opacity: 0.25),
                        InstrumentColor.brassHi.color(opacity: 0.72),
                        InstrumentColor.brassLo.color(opacity: 0.25)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1, height: 18)
            .padding(.horizontal, 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
