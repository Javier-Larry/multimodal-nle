import AutoEdit
import EditTools
import SwiftUI

/// AI panel backed by the single DeepSeek connection. Nothing is applied
/// until the user approves a candidate.
struct AssistantPanel: View {
    @ObservedObject var model: TimelineDemoModel
    @ObservedObject var settings: LLMSettingsStore
    @State private var theme = "蓝色 冷静 科技感"
    @State private var style: EditStyle = .energetic
    @State private var pacing: EditPacing = .fastCut
    @State private var duration: Double = 15
    @State private var showsSettings = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    providerRow
                    if !settings.isReady {
                        Button("验证并连接 DeepSeek…") {
                            showsSettings = true
                        }
                        .buttonStyle(InstrumentSecondaryButtonStyle())
                    }
                    briefControls
                    generateButton
                    if let stage = model.assistantStage {
                        HStack(spacing: 7) {
                            AgentOrbMark(size: 18)
                            Text(stage)
                                .font(InstrumentTypography.caption)
                                .foregroundStyle(InstrumentColor.linen.color)
                        }
                    }
                    if let error = model.assistantError {
                        Text(error)
                            .font(InstrumentTypography.caption)
                            .foregroundStyle(InstrumentColor.danger.color)
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(
                                    cornerRadius: InstrumentMetric.radiusCard,
                                    style: .continuous
                                )
                                .fill(InstrumentColor.hideBase.color)
                            )
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let candidate = model.assistantCandidate {
                        candidateCard(candidate)
                    }
                    Text(footnote)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
            }
        }
        .background(InstrumentColor.hideDeep.color)
        .tint(EditorPalette.accent)
        .sheet(isPresented: $showsSettings) {
            LLMSettingsView(
                store: settings,
                onVerify: { key in await model.verifyDeepSeekKey(key) },
                onClose: { showsSettings = false }
            )
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            AgentOrbView(activity: model.agentOrbActivity, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text("AI 助手")
                    .font(InstrumentTypography.title)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("NUCLEUS")
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.3)
                    .foregroundStyle(InstrumentColor.phosphor.color(opacity: 0.76))
            }
            Spacer()
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("连接 DeepSeek 与 API key")
            Button {
                model.showsAssistant = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("关闭 AI 助手")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var providerRow: some View {
        HStack(spacing: 6) {
            InstrumentLamp(
                color: settings.isReady
                    ? InstrumentColor.success
                    : InstrumentColor.warning,
                isOn: settings.isReady,
                size: 5
            )
            Text("DeepSeek")
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .foregroundStyle(InstrumentColor.linen.color)
            Spacer()
            Text(keyStatus)
                .font(InstrumentTypography.caption)
                .foregroundStyle(
                    settings.isReady
                        ? InstrumentColor.smoke.color
                        : InstrumentColor.warning.color
                )
                .lineLimit(1)
        }
    }

    private var briefControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("主题 / 提示词", text: $theme)
                .textFieldStyle(.plain)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .instrumentInputChrome()
            HStack {
                Picker("风格", selection: $style) {
                    ForEach(EditStyle.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .controlSize(.small)
                Picker("节奏", selection: $pacing) {
                    ForEach(EditPacing.allCases, id: \.self) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
                .controlSize(.small)
            }
            .font(InstrumentTypography.caption)
            HStack {
                Text("时长")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                Slider(value: $duration, in: 5...90, step: 5)
                    .controlSize(.small)
                    .tint(EditorPalette.accent)
                Text("\(Int(duration))s")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.bone.color)
            }
        }
    }

    private var generateButton: some View {
        Button {
            Task {
                await model.generateAssistant(
                    AssistantRequest(
                        theme: theme,
                        style: style,
                        pacing: pacing,
                        targetSeconds: duration,
                        provider: LLMProviderSettings(
                            kind: settings.kind,
                            model: settings.model,
                            baseURL: settings.baseURL,
                            includeImages: settings.includeImages
                        ),
                        apiKey: settings.apiKey,
                        allowCloud: settings.cloudAllowed
                    )
                )
            }
        } label: {
            HStack {
                Image(systemName: "wand.and.sparkles")
                Text(model.assistantStage == nil ? "生成剪辑" : "生成中…")
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(InstrumentPrimaryButtonStyle())
        .disabled(!canGenerate)
    }

    private var canGenerate: Bool {
        model.assistantStage == nil
            && !model.assetURLs.isEmpty
            && settings.isReady
    }

    private var keyStatus: String {
        settings.statusText
    }

    private var footnote: String {
        if !settings.isReady {
            return "还没有连接 DeepSeek：打开设置，验证 API key 后即可生成候选。"
        }
        return "会把 brief、素材目录和可选 storyboard 抽帧发给 DeepSeek。key 只存 Keychain，应用前可撤销。"
    }

    private func candidateCard(_ candidate: AssistantCandidate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(candidate.plan.name)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text("\(candidate.provider) · \(candidate.model)")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            Text(candidate.summary)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
            if candidate.storyboardFrames > 0 {
                Text("模型看过 \(candidate.storyboardFrames) 帧 storyboard")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.danger.color)
            }
            Button("应用到时间轴") {
                model.applyAssistantCandidate()
            }
            .buttonStyle(InstrumentPrimaryButtonStyle())
        }
        .padding(10)
        .background {
            let shape = RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            shape.fill(InstrumentColor.hideBase.color)
                .overlay {
                    shape.strokeBorder(EditorPalette.stroke, lineWidth: 1)
                }
        }
    }
}
