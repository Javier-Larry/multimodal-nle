import AutoEdit
import SwiftUI

/// The preview supports DeepSeek only. This sheet is the one place where a
/// user connects, verifies, or revokes that connection.
struct LLMSettingsView: View {
    @ObservedObject var store: LLMSettingsStore
    let onVerify: (String) async -> String?
    let onClose: () -> Void
    @State private var keyDraft = ""
    @State private var savedMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("连接 DeepSeek")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("关闭", action: onClose)
            }
            Text("这个预览版只支持 DeepSeek。AI 功能需要联网，也需要一个 DeepSeek API key。")
                .font(.system(size: 11))
                .foregroundStyle(EditorPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let url = URL(string: "https://platform.deepseek.com/api_keys") {
                Link("获取 DeepSeek API key", destination: url)
                    .font(.system(size: 11))
            }
            Form {
                LabeledContent("模型") {
                    Text("\(store.kind.displayName) · \(store.model)")
                        .foregroundStyle(EditorPalette.secondaryText)
                }
                Toggle("发送 storyboard 抽帧用于视觉规划与复审", isOn: $store.includeImages)
            }
            .formStyle(.grouped)
            VStack(alignment: .leading, spacing: 6) {
                SecureField("粘贴 DeepSeek API key", text: $keyDraft)
                    .textFieldStyle(.roundedBorder)
                    .disabled(store.isVerifying)
                HStack {
                    Button(store.isVerifying ? "验证中…" : "验证并连接") {
                        connect()
                    }
                    .disabled(
                        store.isVerifying
                            || keyDraft.trimmingCharacters(in: .whitespaces).isEmpty
                    )
                    Button("断开并删除 key") {
                        savedMessage = nil
                        store.clearKey()
                    }
                    .disabled(!store.hasKey && store.verificationError == nil)
                    Spacer()
                    Text(store.statusText)
                        .font(.system(size: 9))
                        .foregroundStyle(
                            store.isReady ? .green : Color.orange
                        )
                }
                if let error = store.verificationError {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let savedMessage {
                    Text(savedMessage)
                        .font(.system(size: 9))
                        .foregroundStyle(EditorPalette.tertiaryText)
                }
            }
            Text(
                "验证会向 DeepSeek 发一次最小请求，可能产生少量费用。连接后，主题/指令、素材目录、"
                    + "转写文本和开启时的 storyboard 抽帧会发给 DeepSeek；图像请求使用 DeepSeek 的视觉模型。"
                    + "Key 只写入 Keychain，不写入工程、日志或仓库。"
            )
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 440)
        .background(EditorPalette.background)
    }

    private func connect() {
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        savedMessage = nil
        store.beginVerification()
        Task { @MainActor in
            let failure = await onVerify(key)
            if let failure {
                store.failVerification(failure)
                return
            }
            if store.acceptVerifiedKey(key) {
                keyDraft = ""
                savedMessage = "已验证并连接。现在可以回到 AI 对话使用 DeepSeek。"
            }
        }
    }
}
