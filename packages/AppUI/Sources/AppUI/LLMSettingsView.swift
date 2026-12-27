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
        VStack(alignment: .leading, spacing: 14) {
            header
            Text("这个预览版只支持 DeepSeek。AI 功能需要联网，也需要一个 DeepSeek API key。")
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.linen.color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if let url = URL(string: "https://platform.deepseek.com/api_keys") {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text("获取 DeepSeek API key")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.mercury.color)
                }
                .buttonStyle(.plain)
            }
            settingsCard
            keyCard
            footnote
        }
        .padding(16)
        .frame(width: 440)
        .background(
            InstrumentSurfaceBackground(
                kind: .chassis,
                cornerRadius: 0,
                grain: true
            )
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            AgentOrbMark(size: 18)
            Text("连接 DeepSeek")
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                InstrumentLamp(
                    color: statusLampColor,
                    isOn: statusLampOn,
                    size: 6
                )
                Text(store.statusText)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(statusTextColor)
                    .lineLimit(1)
            }
            Button("关闭", action: onClose)
                .buttonStyle(InstrumentQuietButtonStyle())
        }
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("模型")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                Spacer(minLength: 8)
                Text("\(store.kind.displayName) · \(store.model)")
                    .font(InstrumentTypography.readout)
                    .foregroundStyle(InstrumentColor.bone.color)
            }
            Rectangle()
                .fill(InstrumentColor.edgeLight.color(opacity: 0.22))
                .frame(height: 1)
            Toggle("发送 storyboard 抽帧用于视觉规划与复审", isOn: $store.includeImages)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
                .tint(InstrumentColor.phosphor.color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentSurface(.panel, cornerRadius: InstrumentMetric.radiusCard)
    }

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SecureField("粘贴 DeepSeek API key", text: $keyDraft)
                .textFieldStyle(.plain)
                .font(InstrumentTypography.readout)
                .foregroundStyle(InstrumentColor.bone.color)
                .disabled(store.isVerifying)
                .instrumentInputChrome()
            HStack(spacing: 6) {
                Button(store.isVerifying ? "验证中…" : "验证并连接") {
                    connect()
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                .disabled(
                    store.isVerifying
                        || keyDraft.trimmingCharacters(in: .whitespaces).isEmpty
                )
                Button("断开并删除 key") {
                    savedMessage = nil
                    store.clearKey()
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .disabled(!store.hasKey && store.verificationError == nil)
                Spacer(minLength: 0)
            }
            if let error = store.verificationError {
                Text(error)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.danger.color)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let savedMessage {
                Text(savedMessage)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.success.color)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentSurface(.panel, cornerRadius: InstrumentMetric.radiusCard)
    }

    private var footnote: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lock.shield")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(InstrumentColor.smoke.color)
                .padding(.top, 2)
            Text(
                "验证会向 DeepSeek 发一次最小请求，可能产生少量费用。连接后，主题/指令、"
                    + "素材目录、转写文本和开启时的 storyboard 抽帧会发给 DeepSeek；"
                    + "图像请求使用 DeepSeek 的视觉模型。"
                    + "Key 只写入 Keychain，不写入工程、日志或仓库。"
            )
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.linen.color.opacity(0.88))
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusLampColor: InstrumentRGB {
        if store.isReady { return InstrumentColor.success }
        if store.verificationError != nil { return InstrumentColor.danger }
        return InstrumentColor.warning
    }

    private var statusLampOn: Bool {
        store.isReady || store.isVerifying || store.verificationError != nil
    }

    private var statusTextColor: Color {
        if store.isReady { return InstrumentColor.linen.color }
        if store.verificationError != nil { return InstrumentColor.danger.color }
        return InstrumentColor.warning.color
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
