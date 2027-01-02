import SwiftUI

extension AssistantPage {
    var header: some View {
        HStack(spacing: 10) {
            AgentOrbView(activity: orbActivity, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text("DeepSeek Harness")
                    .font(InstrumentTypography.title)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("NUCLEUS / AGENT WORKSPACE")
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.3)
                    .foregroundStyle(InstrumentColor.signal.color(opacity: 0.78))
            }
            Spacer()
            Button("能力中心") {
                showsBottomLayer = true
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("HDR/XML 导出、Lottie 渲染、音频降噪、本机语义素材库与转写")
            Button {
                model.agentAllowNetwork.toggle()
            } label: {
                Label(
                    model.agentAllowNetwork ? "联网工具已开" : "允许联网工具",
                    systemImage: model.agentAllowNetwork ? "globe" : "globe"
                )
                .font(InstrumentTypography.caption)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help(
                model.agentAllowNetwork
                    ? "已允许 AI 调用 web_search 与受限 curl/wget 下载；再次点击关闭"
                    : "允许 AI 搜索或用受限 curl/wget 下载到工程目录"
            )
            HStack(spacing: 6) {
                InstrumentLamp(
                    color: settings.isReady
                        ? InstrumentColor.success
                        : InstrumentColor.warning,
                    isOn: settings.isReady
                )
                Text("\(settings.kind.displayName) · \(settings.statusText)")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(
                        settings.isReady
                            ? InstrumentColor.linen.color
                            : InstrumentColor.warning.color
                    )
                    .lineLimit(1)
            }
            Button("重启") {
                web.restart(apiKey: settings.apiKey ?? "", model: model)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("重新启动本地 DeepSeek Harness 工作区")
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("连接 DeepSeek 与 API key")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(InstrumentColor.hideDeep.color)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.stroke).frame(height: 1)
        }
    }

    func messageRow(_ message: AssistantChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 60) }
            Text(message.text)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineSpacing(2)
                .textSelection(.enabled)
                .padding(10)
                .background {
                    let shape = RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                    shape.fill(
                        message.role == .user
                            ? InstrumentColor.hideRaised.color
                            : InstrumentColor.hideBase.color
                    )
                    .overlay {
                        shape.strokeBorder(
                            message.role == .user
                                ? InstrumentColor.focus.color(opacity: 0.24)
                                : InstrumentColor.edgeLight.color(opacity: 0.3),
                            lineWidth: 1
                        )
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            if message.role == .assistant { Spacer(minLength: 60) }
        }
        .id(message.id)
    }

    var canSend: Bool {
        let hasText = !draft
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText && settings.isReady && !model.isAgentRunning
    }

    var connectBanner: some View {
        HStack(spacing: 10) {
            InstrumentLamp(color: InstrumentColor.warning, isOn: true, size: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text("先连接 DeepSeek")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("AI 剪辑需要联网和 DeepSeek API key；key 只存本机 Keychain。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("验证并连接…") { showsSettings = true }
                .buttonStyle(InstrumentPrimaryButtonStyle())
        }
        .padding(10)
        .background {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            .fill(InstrumentColor.hideBase.color)
            .overlay {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusCard,
                    style: .continuous
                )
                .strokeBorder(
                    InstrumentColor.warning.color(opacity: 0.22),
                    lineWidth: 1
                )
            }
        }
        .frame(maxWidth: 860)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}
