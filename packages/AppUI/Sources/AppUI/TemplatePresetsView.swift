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
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                InstrumentSectionTitle(title: "我的模板")
                Button {
                    deleteSelected()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 12, height: 12)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .disabled(selection == nil)
                .help("删除选中的自定义模板")
            }
            Picker("模板", selection: $selection) {
                Text("未选择").tag(UUID?.none)
                ForEach(presets) { preset in
                    Text(preset.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .tag(UUID?.some(preset.id))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .font(InstrumentTypography.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: selection) { _, id in
                guard let preset = presets.first(where: { $0.id == id }) else {
                    return
                }
                onApply(preset)
            }
            HStack(spacing: 6) {
                TextField("模板名称", text: $name)
                    .textFieldStyle(.plain)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .instrumentInputChrome()
                Button("保存") {
                    saveCurrent()
                }
                .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
                .disabled(
                    current.title.trimmingCharacters(in: .whitespaces).isEmpty
                        && name.isEmpty
                )
                .fixedSize()
            }
            if presets.isEmpty {
                Text("保存当前设置后，可一键切换多套模板参数。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color.opacity(0.86))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentSurface(.raised, cornerRadius: InstrumentMetric.radiusCard)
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
