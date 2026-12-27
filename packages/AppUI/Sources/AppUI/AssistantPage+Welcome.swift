import SwiftUI

extension AssistantPage {
    var welcomeState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                InstrumentColor.orbOrbit.color(opacity: 0.22),
                                InstrumentColor.orbCyan.color(opacity: 0.075),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: 172
                        )
                    )
                    .frame(width: 340, height: 340)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                AgentOrbAperture(activity: model.agentOrbActivity)
            }
                .padding(.bottom, 10)
            Text("NUCLEUS / EDIT AGENT")
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .tracking(1.8)
                .foregroundStyle(InstrumentColor.phosphor.color(opacity: 0.82))
                .padding(.bottom, 8)
            Text("今天，想剪出什么？")
                .font(InstrumentTypography.display)
                .foregroundStyle(InstrumentColor.bone.color)
                .multilineTextAlignment(.center)
            Text(
                "先导入素材，再把想法交给核心。模板不需要 API key；"
                    + "自由主题与剪辑指令会连接 DeepSeek。"
                    + "任何修改都先给你确认。"
            )
            .font(InstrumentTypography.body)
            .foregroundStyle(InstrumentColor.linen.color)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .frame(maxWidth: 520)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            welcomeSuggestions
                .padding(.top, 20)
            Spacer(minLength: 10)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, minHeight: 560)
    }

    private var welcomeSuggestions: some View {
        let suggestions = AssistantWelcomeState.suggestions(for: mode)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                ForEach(suggestions) { suggestion in
                    welcomeSuggestionButton(suggestion)
                }
            }
            VStack(spacing: 8) {
                ForEach(suggestions) { suggestion in
                    welcomeSuggestionButton(suggestion)
                }
            }
        }
    }

    private func welcomeSuggestionButton(
        _ suggestion: AssistantWelcomeSuggestion
    ) -> some View {
        Button {
            applyWelcomeSuggestion(suggestion)
        } label: {
            Text(suggestion.label)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(InstrumentSecondaryButtonStyle())
        .help("只填入设置与输入框，不自动发送")
    }
}
