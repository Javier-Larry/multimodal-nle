import AutoEdit
import EditTools
import SwiftUI
import TimelineCore

// Dedicated AI conversation page. It is the product's AI surface: the user
// states intent, the assistant generates a candidate, and nothing is applied
// without approval. Settings follow the harness pattern: the mode bar and the
// parameter tray live directly under the composer instead of a side column.
// swiftlint:disable:next type_body_length
struct AssistantPage: View {
    @ObservedObject var model: TimelineDemoModel
    @ObservedObject var settings: LLMSettingsStore
    enum PageMode: String, CaseIterable {
        case template = "模板"
        case free = "自由主题"
        case agent = "剪辑指令"
        case theme = "主题成片"
    }

    @State var draft = ""
    @State var mode: PageMode = .template
    @State var template: EditTemplateKind = .review
    @State var talkID: AssetID?
    @State var musicID: AssetID?
    @State var typewriterTitle = true
    @State var subtitles = true
    @State var duckMusic = true
    @State var title = "相机测评"
    @State var hostName = "小林"
    @State var tagline = "轻一点，更快一点"
    @State var theme = "把这段素材剪成有片头片尾的成片"
    @State var style: EditStyle = .energetic
    @State var pacing: EditPacing = .fastCut
    @State var duration: Double = 15
    @State var themeCaptionMode: ThemeCaptionMode = .auto
    @State var themeDuration: Double = 0
    @State var themeStyle: EditStyle = .cinematic
    @State var themePacing: EditPacing = .moderate
    @State var themeMusicID: AssetID?
    @State var themeReference = ""
    @State var showsSettings = false
    @State var showsDockSettings = false
    @State var agentCandidateCount = 1
    @State var agentMode: EditAgentMode = .cut
    @State var onlyCutClipID: ClipID?
    @State var showsOnlyCutPicker = false
    @State var previousAgentMode: EditAgentMode = .cut
    @FocusState var composerFocused: Bool

    var body: some View {
        chat
            .background(EditorPalette.background)
            .sheet(isPresented: $showsSettings) {
                LLMSettingsView(
                    store: settings,
                    onVerify: { key in await model.verifyDeepSeekKey(key) },
                    onClose: { showsSettings = false }
                )
            }
            .sheet(
                isPresented: $showsOnlyCutPicker,
                onDismiss: handleOnlyCutPickerDismiss
            ) {
                OnlyCutClipPicker(
                    model: model,
                    selectedClipID: $onlyCutClipID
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
            if let candidate = model.themeCandidate {
                themeCandidateCard(candidate).id("theme-candidate")
            }
            if let candidate = model.templateCandidate {
                templateCandidateCard(candidate).id("candidate")
            } else if let candidate = model.assistantCandidate {
                candidateCard(candidate).id("candidate")
            }
        }
        .padding(18)
        .frame(maxWidth: 860)
        .frame(maxWidth: .infinity)
    }

    private var composer: some View {
        VStack(spacing: 10) {
            VStack(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField(composerPlaceholder, text: $draft, axis: .vertical)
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
                                ? InstrumentColor.focus.color(opacity: 0.55)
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
            settingsDock
        }
        .frame(maxWidth: 880)
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(InstrumentColor.hideDeep.color)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.stroke).frame(height: 1)
        }
    }

    private var composerNote: String {
        if mode == .template {
            return "模板生成不需要模型或 key；成片时长由素材决定。"
        }
        if !settings.isReady {
            return "还没有连接 DeepSeek：在设置里验证 API key 后，AI 功能才可用。"
        }
        if mode == .theme {
            return "主题成片只使用媒体池里已导入的画面与可选配乐，会调用 DeepSeek 生成镜头、字幕和节奏；不搜索或下载素材。"
        }
        if mode == .agent {
            if agentMode == .onlyCut {
                return "Only Cut 只会改动你选中的片段：指令、片段与时间线摘要会发给 DeepSeek；其它片段、轨道与标记保持不变。应用后可一次撤销。"
            }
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
        if mode == .theme {
            sendTheme(text: text)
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

    private func sendTemplate(text: String) {
        if template.needsNarration, talkID == nil {
            model.appendAssistantMessage(
                .assistant,
                "测评模板需要先在输入框下方的「参数」里选一段口播素材。"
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
