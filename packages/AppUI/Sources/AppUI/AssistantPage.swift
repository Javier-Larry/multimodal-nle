// swiftlint:disable file_length
import AutoEdit
import EditTools
import SwiftUI
import TimelineCore

// Dedicated AI conversation page. It is the product's AI surface: the user
// states intent, the assistant generates a candidate, and nothing is applied
// without approval.
// swiftlint:disable:next type_body_length
struct AssistantPage: View {
    @ObservedObject var model: TimelineDemoModel
    @ObservedObject var settings: LLMSettingsStore
    enum PageMode: String, CaseIterable {
        case template = "模板"
        case free = "自由主题"
        case agent = "剪辑指令"
    }

    @State var draft = ""
    @State var mode: PageMode = .template
    @State private var template: EditTemplateKind = .review
    @State private var talkID: AssetID?
    @State private var musicID: AssetID?
    @State private var typewriterTitle = true
    @State private var subtitles = true
    @State private var duckMusic = true
    @State private var title = "相机测评"
    @State private var hostName = "小林"
    @State private var tagline = "轻一点，更快一点"
    @State private var theme = "把这段素材剪成有片头片尾的成片"
    @State private var style: EditStyle = .energetic
    @State private var pacing: EditPacing = .fastCut
    @State private var duration: Double = 15
    @State var showsSettings = false
    @State var agentCandidateCount = 1
    @State var agentMode: EditAgentMode = .cut
    @FocusState private var composerFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            chat
            Divider().overlay(EditorPalette.stroke)
            sidebar.frame(width: 280)
        }
        .background(EditorPalette.background)
        .sheet(isPresented: $showsSettings) {
            LLMSettingsView(
                store: settings,
                onVerify: { key in await model.verifyDeepSeekKey(key) },
                onClose: { showsSettings = false }
            )
        }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    if AssistantWelcomeState.isWelcome(model) {
                        welcomeState
                    } else {
                        conversationContent
                    }
                }
                .onChange(of: model.assistantMessages.count) { _, _ in
                    withAnimation {
                        proxy.scrollTo(model.assistantMessages.last?.id)
                    }
                }
            }
            if !settings.isReady, mode != .template {
                connectBanner
            }
            composer
        }
        .background(
            InstrumentSurfaceBackground(kind: .chassis, grain: true)
        )
    }

    private var conversationContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.assistantMessages) { message in
                messageRow(message)
            }
            if !model.agentStreamingText.isEmpty {
                agentStreamingBubble
            }
            if let stage = model.agentStage ?? model.assistantStage {
                HStack(spacing: 7) {
                    AgentOrbMark(size: 18)
                    Text(stage)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.linen.color)
                }
                .padding(.leading, 2)
            }
            if let error = model.agentError {
                HStack(alignment: .top, spacing: 8) {
                    InstrumentLamp(
                        color: InstrumentColor.danger,
                        isOn: true,
                        size: 6
                    )
                    .padding(.top, 5)
                    Text(error)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.linen.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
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
                            InstrumentColor.danger.color(opacity: 0.25),
                            lineWidth: 1
                        )
                    }
                )
            }
            if let plan = model.agentPlan {
                agentPlanCard(plan)
            }
            if !model.agentCandidates.isEmpty {
                agentCandidateSection
            }
            if let candidate = model.templateCandidate {
                templateCandidateCard(candidate).id("candidate")
            } else if let candidate = model.assistantCandidate {
                candidateCard(candidate).id("candidate")
            }
        }
        .padding(18)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("说说想剪什么…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(InstrumentTypography.body)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1...4)
                    .focused($composerFocused)
                    .padding(.vertical, 7)
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 16, height: 14)
                }
                .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
                .disabled(!canSend)
                .help("发送")
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(
                InstrumentSurfaceBackground(
                    kind: .recessed,
                    cornerRadius: 10
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        composerFocused
                            ? InstrumentColor.mercury.color(opacity: 0.55)
                            : InstrumentColor.edgeLight.color(opacity: 0.3),
                        lineWidth: composerFocused ? 1.4 : 1
                    )
            }
            .animation(InstrumentMotion.selection, value: composerFocused)
            Text(composerNote)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(InstrumentColor.hideDeep.color)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.stroke).frame(height: 1)
        }
    }

    private var composerNote: String {
        if mode == .template {
            return "模板生成不需要模型或 key。"
        }
        if !settings.isReady {
            return "还没有连接 DeepSeek：在设置里验证 API key 后，AI 功能才可用。"
        }
        if mode == .agent {
            return "剪辑指令会把指令、时间线摘要与素材信息发给 DeepSeek；应用前先看候选，应用后可一次撤销。"
        }
        return "会把主题、素材目录与可选抽帧发给 DeepSeek；生成的是候选，应用前不会改时间线。"
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        model.appendAssistantMessage(.user, text)
        if mode == .agent {
            sendAgent(text: text)
            return
        }
        if mode == .template {
            sendTemplate(text: text)
            return
        }
        guard settings.isReady else {
            model.appendAssistantMessage(
                .assistant,
                "还不能调用模型：\(settings.statusText)。请先在 AI 模型设置里连接 DeepSeek。"
            )
            return
        }
        let prompt = theme.isEmpty ? text : "\(text)\n主题：\(theme)"
        Task {
            await model.generateAssistant(
                AssistantRequest(
                    theme: prompt,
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
            model.appendAssistantGenerationReply()
        }
    }

    private var currentPreset: TemplatePreset {
        TemplatePreset(
            name: title.isEmpty ? "未命名" : title,
            template: template,
            title: title,
            hostName: hostName,
            tagline: tagline,
            style: style,
            pacing: pacing,
            durationSeconds: duration,
            typewriterTitle: typewriterTitle,
            subtitles: subtitles,
            duckMusic: duckMusic
        )
    }

    private func apply(_ preset: TemplatePreset) {
        template = preset.template
        title = preset.title
        hostName = preset.hostName
        tagline = preset.tagline
        style = preset.style
        pacing = preset.pacing
        duration = preset.durationSeconds
        typewriterTitle = preset.typewriterTitle
        subtitles = preset.subtitles
        duckMusic = preset.duckMusic
    }

    private func sendTemplate(text: String) {
        if template.needsNarration, talkID == nil {
            model.appendAssistantMessage(
                .assistant,
                "测评模板需要先选一段口播素材（侧栏「口播素材」）。"
            )
            return
        }
        let finalTitle = title.trimmingCharacters(in: .whitespaces)
        Task {
            await model.generateTemplateAssistant(
                TemplateAssistantRequest(
                    template: template,
                    title: finalTitle.isEmpty ? text : finalTitle,
                    hostName: hostName,
                    talkAssetID: talkID,
                    musicAssetID: musicID,
                    style: style,
                    pacing: pacing,
                    targetSeconds: duration,
                    typewriterTitle: typewriterTitle,
                    tagline: tagline,
                    subtitles: subtitles,
                    duckMusic: duckMusic
                )
            )
            model.appendTemplateGenerationReply()
        }
    }

}

extension AssistantPage {
    /// Starter prompts only prefill existing controls. They never send a
    /// request or touch the timeline; the user still confirms through the
    /// normal send action.
    func applyWelcomeSuggestion(_ suggestion: AssistantWelcomeSuggestion) {
        let prefill = suggestion.action.prefill
        mode = prefill.mode
        if let agentMode = prefill.agentMode { self.agentMode = agentMode }
        if let template = prefill.template { self.template = template }
        if let title = prefill.title { self.title = title }
        if let theme = prefill.theme { self.theme = theme }
        draft = prefill.draft
        composerFocused = true
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("生成设置")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Spacer()
                Text("CONSOLE / 01")
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            Picker("方式", selection: $mode) {
                ForEach(PageMode.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .tint(EditorPalette.accent)
            if mode == .agent {
                agentControls
            } else if mode == .template {
                templateControls
                TemplatePresetsView(current: currentPreset) { preset in
                    apply(preset)
                }
            } else {
                freeControls
            }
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
            Divider().overlay(EditorPalette.stroke)
            VStack(alignment: .leading, spacing: 4) {
                Text("选中片段")
                    .font(InstrumentTypography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(InstrumentColor.linen.color)
                Text(model.selectedClipDescription)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(2)
                Button("只重剪这一段") {
                    model.recutSelectedSegmentFromAssistant()
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
                .disabled(!model.canRecutSelectedSegment)
            }
            Divider().overlay(EditorPalette.stroke)
            HStack(spacing: 6) {
                InstrumentLamp(
                    color: InstrumentColor.phosphor,
                    isOn: !model.assetURLs.isEmpty,
                    size: 5
                )
                Text("\(model.assetURLs.count) 个素材")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            Spacer()
        }
        .padding(16)
        .tint(EditorPalette.accent)
        .background(InstrumentColor.hideBase.color)
    }

    @ViewBuilder
    private var templateControls: some View {
        Picker("模板", selection: $template) {
            ForEach(EditTemplateKind.allCases, id: \.self) { value in
                Text(value.displayName).tag(value)
            }
        }
        .controlSize(.small)
        .font(InstrumentTypography.caption)
        TextField("片头标题", text: $title)
            .textFieldStyle(.plain)
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.bone.color)
            .instrumentInputChrome()
        if template.needsNarration {
            Picker("口播素材", selection: $talkID) {
                Text("未选择").tag(AssetID?.none)
                ForEach(model.talkAssetChoices, id: \.id) { choice in
                    Text(choice.name).tag(AssetID?.some(choice.id))
                }
            }
            .controlSize(.small)
            .font(InstrumentTypography.caption)
            TextField("主播名字条（可空）", text: $hostName)
                .textFieldStyle(.plain)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .instrumentInputChrome()
        }
        Picker("背景音乐（可空）", selection: $musicID) {
            Text("无").tag(AssetID?.none)
            ForEach(model.musicAssetChoices, id: \.id) { choice in
                Text(choice.name).tag(AssetID?.some(choice.id))
            }
        }
        .controlSize(.small)
        .font(InstrumentTypography.caption)
        if template == .promo {
            TextField("宣传语（可空）", text: $tagline)
                .textFieldStyle(.plain)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .instrumentInputChrome()
        }
        Toggle("标题逐字出现", isOn: $typewriterTitle)
            .controlSize(.small)
            .toggleStyle(.switch)
            .font(InstrumentTypography.caption)
            .tint(InstrumentColor.phosphor.color)
        if template.needsNarration {
            Toggle("生成口播字幕", isOn: $subtitles)
                .controlSize(.small)
                .toggleStyle(.switch)
                .font(InstrumentTypography.caption)
                .tint(InstrumentColor.phosphor.color)
            if musicID != nil {
                Toggle("口播时压低音乐", isOn: $duckMusic)
                    .controlSize(.small)
                    .toggleStyle(.switch)
                    .font(InstrumentTypography.caption)
                    .tint(InstrumentColor.phosphor.color)
            }
        }
        commonStyleControls
        Text("模板生成不需要 key。")
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.smoke.color)
    }

    @ViewBuilder
    private var freeControls: some View {
        Text("模型：\(settings.kind.displayName) · \(settings.model)")
            .font(InstrumentTypography.mono(10))
            .foregroundStyle(InstrumentColor.smoke.color)
        TextField("主题 / 提示词", text: $theme, axis: .vertical)
            .textFieldStyle(.plain)
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.bone.color)
            .lineLimit(2...4)
            .instrumentInputChrome()
        commonStyleControls
    }

    private var commonStyleControls: some View {
        Group {
            Picker("风格", selection: $style) {
                ForEach(EditStyle.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .controlSize(.small)
            .font(InstrumentTypography.caption)
            Picker("节奏", selection: $pacing) {
                ForEach(EditPacing.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .controlSize(.small)
            .font(InstrumentTypography.caption)
        }
    }
}
