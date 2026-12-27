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

    private let tickHeights: [CGFloat] = [4, 7, 5, 9, 11, 9, 5, 7, 4]

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            HStack(alignment: .center, spacing: 14) {
                stepPlate
                titleColumn
            }
            Text(steps[step].detail)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.linen.color)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .padding(22)
        .frame(width: 420)
        .background(
            InstrumentSurfaceBackground(
                kind: .chassis,
                cornerRadius: InstrumentMetric.radiusDialog,
                grain: true
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusDialog,
                style: .continuous
            )
            .strokeBorder(EditorPalette.stroke, lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.5), radius: 24, y: 10)
    }

    private var header: some View {
        HStack(spacing: 8) {
            AgentOrbMark(size: 18)
            Text("NUCLEUS / QUICK START")
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(InstrumentColor.phosphor.color(opacity: 0.82))
            Spacer(minLength: 0)
        }
    }

    private var stepPlate: some View {
        VStack(spacing: 8) {
            Image(systemName: steps[step].icon)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(InstrumentColor.mercury.color)
                .frame(width: 78, height: 66)
                .background(
                    InstrumentSurfaceBackground(
                        kind: .recessed,
                        cornerRadius: 10
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            InstrumentColor.mercury.color(opacity: 0.24),
                            lineWidth: 1
                        )
                }
            calibrationTicks
        }
    }

    private var calibrationTicks: some View {
        HStack(spacing: 3) {
            ForEach(tickHeights.indices, id: \.self) { index in
                Capsule()
                    .fill(
                        index == tickHeights.count / 2
                            ? InstrumentColor.mercury.color
                            : InstrumentColor.brassLo.color
                    )
                    .frame(width: 1.5, height: tickHeights[index])
            }
        }
        .frame(height: 11)
        .accessibilityHidden(true)
    }

    private var titleColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(steps[step].title)
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(steps.indices, id: \.self) { index in
                        Circle()
                            .fill(
                                index == step
                                    ? InstrumentColor.mercury.color
                                    : InstrumentColor.bone.color(opacity: 0.22)
                            )
                            .frame(width: 6, height: 6)
                    }
                }
                Text("步骤 \(step + 1) / \(steps.count)")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button("跳过") {
                model.completeOnboarding()
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            Spacer(minLength: 0)
            if step > 0 {
                Button("上一步") {
                    step -= 1
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            Button(step == steps.count - 1 ? "开始使用" : "下一步") {
                if step == steps.count - 1 {
                    model.completeOnboarding()
                } else {
                    step += 1
                }
            }
            .buttonStyle(InstrumentPrimaryButtonStyle())
        }
    }
}
