import AutoEdit
import SwiftUI

/// Provider presets and the user's own API key. Keys go to Keychain only.
struct LLMSettingsView: View {
    @ObservedObject var store: LLMSettingsStore
    let onClose: () -> Void
    @State private var keyDraft = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AI 模型设置")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("关闭", action: onClose)
            }
            Form {
                Picker("厂商", selection: $store.kind) {
                    ForEach(LLMProviderKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                TextField("模型", text: $store.model)
                TextField("Base URL", text: $store.baseURL)
                    .disabled(!needsBaseURL)
                Toggle("把 storyboard 抽帧发给模型", isOn: $store.includeImages)
            }
            .formStyle(.grouped)
            VStack(alignment: .leading, spacing: 6) {
                Text(store.kind == .local ? "本地模式不需要 key。" : "API key（只写入 Keychain）")
                    .font(.system(size: 10))
                    .foregroundStyle(EditorPalette.secondaryText)
                if store.kind != .local {
                    SecureField("粘贴 key", text: $keyDraft)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Button("保存 key") {
                            message = store.saveKey(keyDraft)
                                ? "已保存到 Keychain"
                                : "保存失败"
                            keyDraft = ""
                        }
                        .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button("清除 key") {
                            store.clearKey()
                            message = "已从 Keychain 清除"
                        }
                        .disabled(!store.hasKey)
                        Spacer()
                        Text(store.hasKey ? "已配置" : "未配置")
                            .font(.system(size: 9))
                            .foregroundStyle(
                                store.hasKey ? .green : .orange
                            )
                    }
                }
                if let message {
                    Text(message)
                        .font(.system(size: 9))
                        .foregroundStyle(EditorPalette.tertiaryText)
                }
            }
            Text("Key 不写入工程、日志或仓库。云端调用只在点「生成剪辑」时发生。")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
        }
        .padding(16)
        .frame(width: 420)
        .background(EditorPalette.background)
    }

    private var needsBaseURL: Bool {
        store.kind == .custom
    }
}
