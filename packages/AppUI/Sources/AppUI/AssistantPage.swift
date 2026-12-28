import AutoEdit
import SwiftUI

/// One conversation, one agent. There are no editing "modes": every request
/// goes to the Swarm-backed DeepSeek agent, which decides whether to reply,
/// ask a question, or call editing tools. Nothing reaches the timeline until
/// the user applies the outcome.
struct AssistantPage: View {
    @ObservedObject var model: TimelineDemoModel
    @ObservedObject var settings: LLMSettingsStore
    @State var draft = ""
    @State var showsSettings = false
    @State var showsHistory = false
    @State var showsSteps = false
    @State var questionDraft = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            chat
            composer
        }
        .background(InstrumentColor.hideDeep.color)
        .sheet(isPresented: $showsSettings) {
            LLMSettingsView(
                store: settings,
                onVerify: { key in await model.verifyDeepSeekKey(key) },
                onClose: { showsSettings = false }
            )
        }
        .popover(isPresented: $showsHistory, arrowEdge: .bottom) {
            historyPopover
                .frame(width: 420)
                .background(InstrumentColor.hideDeep.color)
        }
    }

    private var chat: some View {
        ScrollViewReader { proxy in
        ScrollView {
            Group {
                if AssistantWelcomeState.isWelcome(model) {
                    welcomeState
                } else {
                    conversationContent
                }
            }
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .id("chat-bottom")
        }
        .onChange(of: model.assistantMessages.count) { _, _ in
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo("chat-bottom", anchor: .bottom)
            }
        }
        }
    }

    @ViewBuilder
    private var conversationContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.assistantMessages) { message in
                messageRow(message)
            }
            if let stage = model.agentStage {
                stageRow(stage)
            }
            if !model.agentToolEvents.isEmpty {
                stepLog
            }
            if !model.agentStreamingText.isEmpty {
                streamingRow
            }
            if let question = model.agentQuestion {
                questionCard(question)
            }
            if let approval = model.agentApproval {
                approvalCard(approval)
            }
            if let error = model.agentError {
                errorCard(error)
            }
            if let outcome = model.agentOutcome {
                outcomeCard(outcome)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if !settings.isReady {
                connectBanner
            }
            VStack(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    TextField(
                        "想怎么剪？例如：以海洋为主题，剪成 30 秒，配简洁字幕…",
                        text: $draft,
                        axis: .vertical
                    )
                    .textFieldStyle(.plain)
                    .font(InstrumentTypography.body)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1...5)
                    .onSubmit { send() }
                    .padding(.vertical, 7)
                    .padding(.leading, 10)
                    .frame(minHeight: 36)
                    if model.isAgentRunning {
                        Button("停止") {
                            model.cancelAgentRun()
                        }
                        .buttonStyle(InstrumentQuietButtonStyle())
                    }
                    Button {
                        send()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(InstrumentPrimaryButtonStyle())
                    .disabled(!canSend)
                    .help("发送给 AI")
                }
                .background {
                    let shape = RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                    shape.fill(InstrumentColor.hideBase.color)
                        .overlay {
                            shape.strokeBorder(
                                InstrumentColor.edgeLight.color(opacity: 0.35),
                                lineWidth: 1
                            )
                        }
                }
                HStack(spacing: 10) {
                    Button {
                        model.agentAllowNetwork.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(
                                systemName: model.agentAllowNetwork
                                    ? "globe"
                                    : "globe.badge.chevron.backward"
                            )
                            Text(
                                model.agentAllowNetwork
                                    ? "联网工具：允许（每次确认）"
                                    : "联网工具：关闭"
                            )
                        }
                    }
                    .buttonStyle(InstrumentQuietButtonStyle())
                    .help("开启后 AI 可请求下载 .cube LUT 或搜索网页；每次调用前都会让你确认。")
                    Spacer()
                    if model.agentAllowNetwork {
                        Text("下载与搜索每次都会先问你")
                            .font(InstrumentTypography.caption)
                            .foregroundStyle(InstrumentColor.warning.color)
                    }
                    Text("改动应用前可撤销")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
                .padding(.horizontal, 2)
            }
            .frame(maxWidth: 860)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, canSend else { return }
        draft = ""
        questionDraft = ""
        showsSteps = false
        model.runAgent(
            instruction: text,
            provider: LLMProviderSettings(
                kind: settings.kind,
                model: settings.model,
                baseURL: settings.baseURL,
                includeImages: settings.includeImages
            ),
            apiKey: settings.apiKey ?? "",
            allowNetwork: model.agentAllowNetwork
        )
    }

    func applyWelcomeSuggestion(_ suggestion: AssistantWelcomeSuggestion) {
        draft = suggestion.prefill.draft
    }
}
