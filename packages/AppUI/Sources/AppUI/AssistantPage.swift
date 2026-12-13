import AutoEdit
import EditTools
import SwiftUI
import TimelineCore

/// Dedicated AI conversation page. It is the product's AI surface: the user
/// states intent, the assistant generates a candidate, and nothing is applied
/// without approval.
struct AssistantPage: View {
    @ObservedObject var model: TimelineDemoModel
    @StateObject private var settings = LLMSettingsStore()
    private enum PageMode: String, CaseIterable {
        case template = "模板"
        case free = "自由主题"
    }

    @State private var draft = ""
    @State private var mode: PageMode = .template
    @State private var template: EditTemplateKind = .review
    @State private var talkID: AssetID?
    @State private var musicID: AssetID?
    @State private var typewriterTitle = true
    @State private var title = "相机测评"
    @State private var hostName = "小林"
    @State private var theme = "把这段素材剪成有片头片尾的成片"
    @State private var style: EditStyle = .energetic
    @State private var pacing: EditPacing = .fastCut
    @State private var duration: Double = 15
    @State private var showsSettings = false
    @FocusState private var composerFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            chat
            Divider().overlay(EditorPalette.stroke)
            sidebar.frame(width: 280)
        }
        .background(EditorPalette.background)
        .sheet(isPresented: $showsSettings) {
            LLMSettingsView(store: settings) { showsSettings = false }
        }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(model.assistantMessages) { message in
                            messageRow(message)
                        }
                        if let stage = model.assistantStage {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(stage)
                                    .font(.system(size: 10))
                                    .foregroundStyle(EditorPalette.secondaryText)
                            }
                            .padding(.leading, 6)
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
                .onChange(of: model.assistantMessages.count) { _, _ in
                    withAnimation {
                        proxy.scrollTo(model.assistantMessages.last?.id)
                    }
                }
            }
            composer
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("说说想剪什么…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .focused($composerFocused)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.black.opacity(0.25))
                    )
                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 26))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            Text("本地模式无需 key；云端调用只在点发送时发生，key 存 Keychain。")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .overlay(alignment: .top) {
            Rectangle().fill(EditorPalette.stroke).frame(height: 1)
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        model.appendAssistantMessage(.user, text)
        if mode == .template {
            sendTemplate(text: text)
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
                    apiKey: settings.apiKey
                )
            )
            model.appendAssistantGenerationReply()
        }
    }

    private func sendTemplate(text: String) {
        if template != .vlog, talkID == nil {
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
                    typewriterTitle: typewriterTitle
                )
            )
            model.appendTemplateGenerationReply()
        }
    }

}

extension AssistantPage {
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("生成设置")
                .font(.system(size: 11, weight: .semibold))
            Picker("方式", selection: $mode) {
                ForEach(PageMode.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            if mode == .template {
                templateControls
            } else {
                freeControls
            }
            HStack {
                Text("时长").font(.system(size: 10))
                Slider(value: $duration, in: 5...90, step: 5)
                Text("\(Int(duration))s")
                    .font(.system(size: 10, design: .monospaced))
            }
            Divider().overlay(EditorPalette.stroke)
            Text("\(model.assetURLs.count) 个素材")
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.secondaryText)
            Spacer()
        }
        .padding(16)
        .background(EditorPalette.panel)
    }

    @ViewBuilder
    private var templateControls: some View {
        Picker("模板", selection: $template) {
            ForEach(EditTemplateKind.allCases, id: \.self) { value in
                Text(value.displayName).tag(value)
            }
        }
        .controlSize(.small)
        TextField("片头标题", text: $title)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
        if template != .vlog {
            Picker("口播素材", selection: $talkID) {
                Text("未选择").tag(AssetID?.none)
                ForEach(model.talkAssetChoices, id: \.id) { choice in
                    Text(choice.name).tag(AssetID?.some(choice.id))
                }
            }
            .controlSize(.small)
            TextField("主播名字条（可空）", text: $hostName)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
        }
        if template == .vlog || template == .review {
            Picker("背景音乐（可空）", selection: $musicID) {
                Text("无").tag(AssetID?.none)
                ForEach(model.musicAssetChoices, id: \.id) { choice in
                    Text(choice.name).tag(AssetID?.some(choice.id))
                }
            }
            .controlSize(.small)
        }
        Toggle("标题逐字出现", isOn: $typewriterTitle)
            .controlSize(.small)
        commonStyleControls
        Text("模板生成本地运行，不需要 key。")
            .font(.system(size: 9))
            .foregroundStyle(EditorPalette.tertiaryText)
    }

    @ViewBuilder
    private var freeControls: some View {
        Picker("厂商", selection: $settings.kind) {
            ForEach(LLMProviderKind.allCases, id: \.self) { value in
                Text(value.displayName).tag(value)
            }
        }
        .controlSize(.small)
        TextField("主题 / 提示词", text: $theme, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(2...4)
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
            Picker("节奏", selection: $pacing) {
                ForEach(EditPacing.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .controlSize(.small)
        }
    }
    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .foregroundStyle(EditorPalette.accent)
            Text("AI 剪辑对话")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Text(settings.kind.displayName)
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.stroke).frame(height: 1)
        }
    }

    private func messageRow(_ message: AssistantChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 60) }
            Text(message.text)
                .font(.system(size: 12))
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(
                            message.role == .user
                                ? EditorPalette.accentSoft
                                : Color.white.opacity(0.06)
                        )
                )
                .fixedSize(horizontal: false, vertical: true)
            if message.role == .assistant { Spacer(minLength: 60) }
        }
        .id(message.id)
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && model.assistantStage == nil
    }

    private func templateCandidateCard(
        _ candidate: TemplateAssistantCandidate
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(candidate.plan.title)
                .font(.system(size: 12, weight: .semibold))
            Text(candidate.plan.template.displayName + " 模板")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
            Text(candidate.summary)
                .font(.system(size: 10))
            Text(
                "片头 \(candidate.score.hasIntro ? "有" : "无") · "
                    + "片尾 \(candidate.score.hasOutro ? "有" : "无") · "
                    + "B-roll \(candidate.score.overlayCount)"
            )
            .font(.system(size: 9))
            .foregroundStyle(EditorPalette.tertiaryText)
            if !candidate.plan.warnings.isEmpty {
                Text(candidate.plan.warnings.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            Button("应用到时间轴") {
                model.applyTemplateCandidate()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.white.opacity(0.06))
        )
    }

    private func candidateCard(_ candidate: AssistantCandidate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(candidate.plan.name)
                .font(.system(size: 12, weight: .semibold))
            Text("\(candidate.provider) · \(candidate.model)")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
            Text(candidate.summary)
                .font(.system(size: 10))
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            Button("应用到时间轴") {
                model.applyAssistantCandidate()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.white.opacity(0.06))
        )
    }
}
