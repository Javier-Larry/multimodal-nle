import AutoEdit
import SwiftUI

/// The AI page is now a thin host for the embedded DeepSeek Harness web
/// workspace. Harness owns the conversation, tool approvals and its own agent
/// loop; our native side only contributes the timeline tools over MCP and the
/// DeepSeek key from Keychain. Stored state used by older chrome helpers is
/// kept so the surrounding Nucleus cards still compile while the web view is
/// the only visible surface.
struct AssistantPage: View {
    @ObservedObject var model: TimelineDemoModel
    @ObservedObject var settings: LLMSettingsStore
    @ObservedObject var web: DSHWebController
    @State var draft = ""
    @State var showsSettings = false
    @State var showsHistory = false
    @State var showsSteps = false
    @State var questionDraft = ""
    @State var showsBottomLayer = false

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                InstrumentColor.hideDeep.color
                switch web.state {
                case .ready:
                    DSHWebPanel(web: web)
                case .idle, .starting:
                    statusPanel(
                        title: "正在启动 DeepSeek Harness",
                        detail: web.statusMessage.isEmpty
                            ? "正在启动本地 agent 工作区…"
                            : web.statusMessage,
                        isError: false
                    )
                case let .failed(message):
                    statusPanel(
                        title: "DeepSeek Harness 未能启动",
                        detail: message,
                        isError: true
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(InstrumentColor.hideDeep.color)
        .onAppear {
            web.ensureStarted(apiKey: settings.apiKey ?? "", model: model)
        }
        .sheet(isPresented: $showsSettings) {
            LLMSettingsView(
                store: settings,
                onVerify: { key in await model.verifyDeepSeekKey(key) },
                onClose: { showsSettings = false }
            )
        }
        .sheet(isPresented: $showsBottomLayer) {
            BottomLayerSheet(model: model) { showsBottomLayer = false }
        }
    }

    var orbActivity: AgentOrbActivity {
        switch web.state {
        case .starting, .idle:
            .working
        case .ready:
            .idle
        case .failed:
            .attention
        }
    }

    private func statusPanel(title: String, detail: String, isError: Bool) -> some View {
        VStack(spacing: 14) {
            AgentOrbView(activity: isError ? .attention : .working, size: 120)
            Text(title)
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
            if !detail.isEmpty {
                Text(detail)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(
                        isError
                            ? InstrumentColor.warning.color
                            : InstrumentColor.linen.color
                    )
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .frame(maxWidth: 560)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isError {
                Button("重新启动 DeepSeek Harness") {
                    web.restart(apiKey: settings.apiKey ?? "", model: model)
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
            }
            Text("工具只通过本机私有 socket 访问你的时间线；模型调用由 DeepSeek Harness 直接连接 DeepSeek。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 560)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func applyWelcomeSuggestion(_ suggestion: AssistantWelcomeSuggestion) {
        draft = suggestion.prefill.draft
    }
}
