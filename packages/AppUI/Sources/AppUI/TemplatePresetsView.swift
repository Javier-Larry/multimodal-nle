import SwiftUI

/// Saves and applies reusable generation settings. Asset/music choices stay in
/// the project, so presets never carry file paths.
struct TemplatePresetsView: View {
    let current: TemplatePreset
    let onApply: (TemplatePreset) -> Void

    @State private var presets: [TemplatePreset] = []
    @State private var selection: UUID?
    @State private var name = ""

    private let store = TemplatePresetStore()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("我的模板")
                    .font(.system(size: 10, weight: .medium))
                Spacer()
                Button {
                    deleteSelected()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(selection == nil)
                .help("删除选中的自定义模板")
            }
            Picker("模板", selection: $selection) {
                Text("未选择").tag(UUID?.none)
                ForEach(presets) { preset in
                    Text(preset.name).tag(UUID?.some(preset.id))
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .onChange(of: selection) { _, id in
                guard let preset = presets.first(where: { $0.id == id }) else {
                    return
                }
                onApply(preset)
            }
            HStack(spacing: 6) {
                TextField("模板名称", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                Button("保存") {
                    saveCurrent()
                }
                .controlSize(.small)
                .disabled(current.title.trimmingCharacters(
                    in: .whitespaces
                ).isEmpty && name.isEmpty)
            }
            if presets.isEmpty {
                Text("保存当前设置后，可一键切换多套模板参数。")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            presets = store.load()
        }
    }

    private func saveCurrent() {
        var preset = current
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        preset.name = trimmed.isEmpty ? current.title : trimmed
        presets.removeAll { $0.name == preset.name }
        presets.append(preset)
        store.save(presets)
        selection = preset.id
        name = ""
    }

    private func deleteSelected() {
        guard let selection else { return }
        presets.removeAll { $0.id == selection }
        store.save(presets)
        self.selection = nil
    }
}
