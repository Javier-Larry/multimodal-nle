import AutoEdit
import EditTools
import SwiftUI

/// Real AI panel: local semantic planning works offline; cloud vendors use the
/// user's own key from Keychain. Nothing is applied until the user approves.
struct AssistantPanel: View {
    @ObservedObject var model: TimelineDemoModel
    @StateObject private var settings = LLMSettingsStore()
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
                    briefControls
                    generateButton
                    if let stage = model.assistantStage {
                        Text(stage)
                            .font(.system(size: 10))
                            .foregroundStyle(EditorPalette.secondaryText)
                    }
                    if let error = model.assistantError {
                        Text(error)
                            .font(.system(size: 10))
                            .foregroundStyle(.red.opacity(0.9))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let candidate = model.assistantCandidate {
                        candidateCard(candidate)
                    }
                    Text("本地模式用 Chinese-CLIP 按主题选镜头；云端模式把 brief、素材目录和 storyboard 抽帧发给你选的模型。key 只存 Keychain，应用前可撤销。")
                        .font(.system(size: 9))
                        .foregroundStyle(EditorPalette.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
            }
        }
        .background(EditorPalette.panel)
        .sheet(isPresented: $showsSettings) {
            LLMSettingsView(store: settings) { showsSettings = false }
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "sparkles")
                .foregroundStyle(EditorPalette.accent)
            Text("AI 助手")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("厂商、模型与 API key")
            Button {
                model.showsAssistant = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var providerRow: some View {
        HStack {
            Picker("", selection: $settings.kind) {
                ForEach(LLMProviderKind.allCases, id: \.self) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            Spacer()
            Text(keyStatus)
                .font(.system(size: 9))
                .foregroundStyle(
                    settings.isReady
                        ? EditorPalette.tertiaryText
                        : Color.orange
                )
        }
    }

    private var briefControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("主题 / 提示词", text: $theme)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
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
            HStack {
                Text("时长")
                    .font(.system(size: 10))
                    .foregroundStyle(EditorPalette.secondaryText)
                Slider(value: $duration, in: 5...90, step: 5)
                Text("\(Int(duration))s")
                    .font(.system(size: 10, design: .monospaced))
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
                        apiKey: settings.apiKey
                    )
                )
            }
        } label: {
            HStack {
                Image(systemName: "wand.and.sparkles")
                Text(model.assistantStage == nil ? "生成剪辑" : "生成中…")
                Spacer()
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .disabled(!canGenerate)
    }

    private var canGenerate: Bool {
        model.assistantStage == nil
            && !model.assetURLs.isEmpty
            && settings.isReady
    }

    private var keyStatus: String {
        if settings.kind == .local {
            return "本地 · 无需 key"
        }
        if settings.hasKey {
            return "key 已存 Keychain"
        }
        return "缺少 key"
    }

    private func candidateCard(_ candidate: AssistantCandidate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(candidate.plan.name)
                .font(.system(size: 11, weight: .semibold))
            Text("\(candidate.provider) · \(candidate.model)")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
            Text(candidate.summary)
                .font(.system(size: 10))
            if candidate.storyboardFrames > 0 {
                Text("模型看过 \(candidate.storyboardFrames) 帧 storyboard")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
            }
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            Button("应用到时间轴") {
                model.applyAssistantCandidate()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.05))
        )
    }
}
