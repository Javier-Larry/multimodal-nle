import SwiftUI

extension AssistantPage {
    var welcomeState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 6)
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                InstrumentColor.orbOrbit.color(opacity: 0.22),
                                InstrumentColor.orbGlow.color(opacity: 0.075),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: 150
                        )
                    )
                    .frame(width: 300, height: 300)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                AgentOrbAperture(activity: model.agentOrbActivity)
            }
                .padding(.bottom, 6)
            Text("NUCLEUS / EDIT AGENT")
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .tracking(1.8)
                .foregroundStyle(InstrumentColor.signal.color(opacity: 0.82))
                .padding(.bottom, 8)
            Text("今天，想剪出什么？")
                .font(InstrumentTypography.display)
                .foregroundStyle(InstrumentColor.bone.color)
                .multilineTextAlignment(.center)
            Text(
                "先导入画面（配乐可选），再把想法交给核心。模板不需要 API key；"
                    + "自由主题、主题成片与剪辑指令会连接 DeepSeek。"
                    + "主题成片只用本地素材，任何修改都先给你确认。"
            )
            .font(InstrumentTypography.body)
            .foregroundStyle(InstrumentColor.linen.color)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .frame(maxWidth: 520)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
            welcomeSuggestions
                .padding(.top, 14)
            Spacer(minLength: 6)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .frame(maxWidth: 880)
        .frame(maxWidth: .infinity, minHeight: 480)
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
