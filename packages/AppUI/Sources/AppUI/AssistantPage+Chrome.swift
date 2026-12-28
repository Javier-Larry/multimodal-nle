import SwiftUI

extension AssistantPage {
    var header: some View {
        HStack(spacing: 10) {
            if AssistantWelcomeState.isWelcome(model) {
                AgentOrbMark(size: 26)
            } else {
                AgentOrbView(activity: model.agentOrbActivity, size: 26)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("AI 剪辑")
                    .font(InstrumentTypography.title)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("NUCLEUS / SWARM EDIT AGENT")
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.3)
                    .foregroundStyle(InstrumentColor.signal.color(opacity: 0.78))
            }
            Spacer()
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
            Button {
                showsHistory.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .medium))
                    Text("历史 \(model.agentRunHistory.count)")
                        .font(InstrumentTypography.caption)
                }
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .disabled(model.agentRunHistory.isEmpty)
            .help("查看已完成的 AI 剪辑记录")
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
