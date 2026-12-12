import SwiftUI

private struct OnboardingStep {
    let icon: String
    let title: String
    let detail: String
}

enum OnboardingStore {
    private static let key = "multimodal-nle.onboarding.seen"

    static var seen: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func markSeen() {
        UserDefaults.standard.set(true, forKey: key)
    }
}

extension TimelineDemoModel {
    public func completeOnboarding() {
        OnboardingStore.markSeen()
        hasSeenOnboarding = true
    }
}

/// Three coach marks, shown once. Each one points at a real control.
struct OnboardingOverlay: View {
    @ObservedObject var model: TimelineDemoModel
    @State private var step = 0

    private let steps: [OnboardingStep] = [
        OnboardingStep(
            icon: "square.and.arrow.down",
            title: "先导入素材",
            detail: "点右上角「导入」，或把视频拖进媒体池。\n示例项目不需要素材也能熟悉界面。"
        ),
        OnboardingStep(
            icon: "hand.draw",
            title: "拖到时间轴",
            detail: "从媒体池把素材拖到 V1 轨道，或双击追加到末尾。\n片段可拖动位置，拖左右边缘修剪。"
        ),
        OnboardingStep(
            icon: "slider.horizontal.3",
            title: "选中片段调参数",
            detail: "点选片段后：预览区可直接拖动/缩放/旋转，\n下方工具条可变速、动画、调色、抠像、遮罩。"
        )
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: steps[step].icon)
                    .font(.system(size: 30))
                    .foregroundStyle(EditorPalette.accent)
                Text(steps[step].title)
                    .font(.system(size: 17, weight: .semibold))
                Text(steps[step].detail)
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(EditorPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    ForEach(steps.indices, id: \.self) { index in
                        Circle()
                            .fill(
                                index == step
                                    ? EditorPalette.accent
                                    : Color.white.opacity(0.2)
                            )
                            .frame(width: 6, height: 6)
                    }
                }
                HStack {
                    Button("跳过") {
                        model.completeOnboarding()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(EditorPalette.tertiaryText)
                    Spacer()
                    if step > 0 {
                        Button("上一步") {
                            step -= 1
                        }
                    }
                    Button(step == steps.count - 1 ? "开始使用" : "下一步") {
                        if step == steps.count - 1 {
                            model.completeOnboarding()
                        } else {
                            step += 1
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(EditorPalette.accent)
                }
            }
            .padding(22)
            .frame(width: 420)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(EditorPalette.panelRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(EditorPalette.stroke)
            )
        }
    }
}
