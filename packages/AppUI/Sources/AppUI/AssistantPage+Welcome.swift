import SwiftUI

extension AssistantPage {
    var welcomeState: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 4)
            AgentOrbAperture(activity: model.agentOrbActivity)
                .padding(.bottom, 6)
            Text("NUCLEUS / SWARM EDIT AGENT")
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .tracking(1.8)
                .foregroundStyle(InstrumentColor.signal.color(opacity: 0.82))
                .padding(.bottom, 8)
            Text("说说想剪成什么样。")
                .font(InstrumentTypography.display)
                .foregroundStyle(InstrumentColor.bone.color)
                .multilineTextAlignment(.center)
            Text(
                "一个对话就能完成排序、裁切、调速、调色、LUT、字幕与样式。"
                    + "需要取舍时我会先问你；下载与搜索每次都要你批准；"
                    + "所有改动先给你看结果，应用后可撤销。"
            )
            .font(InstrumentTypography.body)
            .foregroundStyle(InstrumentColor.linen.color)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .frame(maxWidth: 540)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
            welcomeSuggestions
                .padding(.top, 14)
            if !model.agentRunHistory.isEmpty {
                Button("查看最近 \(model.agentRunHistory.count) 条成片记录") {
                    showsHistory = true
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .padding(.top, 10)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(maxWidth: 880)
        .frame(maxWidth: .infinity, minHeight: 420)
    }

    var welcomeSuggestionList: [AssistantWelcomeSuggestion] {
        [
            AssistantWelcomeSuggestion(
                label: "海洋短片 · 排序 + 字幕",
                action: .draft(
                    "把现有素材按从平静到壮阔的顺序排好，剪成 30 秒的海洋短片，配简洁的字幕和右下角小标题。"
                )
            ),
            AssistantWelcomeSuggestion(
                label: "海洋短片 · 冷青色调",
                action: .draft(
                    "以海洋为主题，把海面镜头剪得更紧凑，做偏冷青的电影色调，过快的镜头加一点慢动作。"
                )
            ),
            AssistantWelcomeSuggestion(
                label: "下载 LUT 并应用",
                action: .draft(
                    "帮我找一个适合海洋题材的 .cube LUT 下载下来，应用到海面镜头上。"
                )
            ),
            AssistantWelcomeSuggestion(
                label: "先看看素材能怎么剪",
                action: .draft(
                    "先看看现有素材和它们的内容，给我两个剪辑方案，再按我选的做。"
                )
            )
        ]
    }

    private var welcomeSuggestions: some View {
        let suggestions = welcomeSuggestionList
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
        .help("只填入输入框，不自动发送")
    }
}
