import TimelineCore
import Testing
@testable import AppUI

@MainActor
@Suite("Agent orb model state")
struct AgentOrbModelStateTests {
    @Test("resolution order: asking wins, then working/streaming, then error, then idle")
    func resolve() {
        #expect(AgentOrbActivity.resolve(
            isAsking: false,
            hasStage: false,
            hasStreamingText: false,
            hasError: false
        ) == .idle)
        #expect(AgentOrbActivity.resolve(
            isAsking: false,
            hasStage: true,
            hasStreamingText: false,
            hasError: false
        ) == .working)
        #expect(AgentOrbActivity.resolve(
            isAsking: false,
            hasStage: true,
            hasStreamingText: true,
            hasError: false
        ) == .streaming)
        // Streaming text alone never implies work without a live stage.
        #expect(AgentOrbActivity.resolve(
            isAsking: false,
            hasStage: false,
            hasStreamingText: true,
            hasError: false
        ) == .idle)
        #expect(AgentOrbActivity.resolve(
            isAsking: false,
            hasStage: false,
            hasStreamingText: false,
            hasError: true
        ) == .attention)
        // A live run outranks a stale error.
        #expect(AgentOrbActivity.resolve(
            isAsking: false,
            hasStage: true,
            hasStreamingText: true,
            hasError: true
        ) == .streaming)
        #expect(AgentOrbActivity.resolve(
            isAsking: true,
            hasStage: false,
            hasStreamingText: false,
            hasError: false
        ) == .asking)
        // Waiting for the user outranks every other flag.
        #expect(AgentOrbActivity.resolve(
            isAsking: true,
            hasStage: true,
            hasStreamingText: true,
            hasError: true
        ) == .asking)
    }

    @Test("the orb mirrors the live stage, streaming and error flags")
    func activityFromModel() {
        let model = TimelineDemoModel()
        #expect(model.agentOrbActivity == .idle)

        model.agentStage = "连接 DeepSeek…"
        #expect(model.agentOrbActivity == .working)
        #expect(model.agentOrbActivity.palette == .monochrome)
        model.agentStreamingText = "正在整理时间线"
        #expect(model.agentOrbActivity == .streaming)
        model.agentStage = nil
        model.agentStreamingText = ""
        model.agentError = "网络超时"
        #expect(model.agentOrbActivity == .attention)
        #expect(model.agentOrbActivity.palette == .monochrome)
        model.agentError = nil
        #expect(model.agentOrbActivity == .idle)
    }

    @Test("a pending question or approval turns the orb asking (cyan)")
    func askingFromModel() {
        let model = TimelineDemoModel()
        model.agentQuestion = AgentQuestion(
            prompt: "用哪个模板？",
            options: ["测评", "Vlog"]
        )
        #expect(model.agentOrbActivity == .asking)
        #expect(model.agentOrbActivity.palette == .asking)
        #expect(!AssistantWelcomeState.isWelcome(model))

        // Waiting for the user outranks a live stage, streaming text and a stale error.
        model.agentStage = "等待回答"
        model.agentStreamingText = "半截输出"
        model.agentError = "先前失败"
        #expect(model.agentOrbActivity == .asking)

        // As soon as the answer lands, the orb falls back to the live run.
        model.agentQuestion = nil
        #expect(model.agentOrbActivity == .streaming)
        model.agentStreamingText = ""
        #expect(model.agentOrbActivity == .working)

        let approval = TimelineDemoModel()
        approval.agentApproval = AgentApproval(
            toolName: "web_search",
            summary: "允许联网搜索？",
            detail: "查询海洋 LUT"
        )
        #expect(approval.agentOrbActivity == .asking)
        #expect(approval.agentOrbActivity.palette == .asking)
        #expect(!AssistantWelcomeState.isWelcome(approval))

        // A finished candidate is not a prompt for the user: the orb calms down.
        let outcome = TimelineDemoModel()
        outcome.agentOutcome = AgentOutcome(
            project: outcome.project,
            sequenceID: outcome.sequenceID,
            summary: "完成"
        )
        #expect(outcome.agentOrbActivity == .idle)
        #expect(outcome.agentOrbActivity.palette == .monochrome)
        #expect(!AssistantWelcomeState.isWelcome(outcome))
    }

    @Test("the welcome state is only the untouched seeded greeting")
    func welcomeState() {
        let model = TimelineDemoModel()
        let originalCount = model.assistantMessages.count
        #expect(AssistantWelcomeState.isWelcome(model))
        #expect(model.assistantMessages.count == originalCount)

        model.assistantMessages.append(
            AssistantChatMessage(role: .user, text: "剪成 30 秒")
        )
        #expect(!AssistantWelcomeState.isWelcome(model))

        let staged = TimelineDemoModel()
        staged.agentStage = "思考中"
        #expect(!AssistantWelcomeState.isWelcome(staged))

        let errored = TimelineDemoModel()
        errored.agentError = "失败"
        #expect(!AssistantWelcomeState.isWelcome(errored))

        let streaming = TimelineDemoModel()
        streaming.agentStreamingText = "正在输出"
        #expect(!AssistantWelcomeState.isWelcome(streaming))

        let asked = TimelineDemoModel()
        asked.agentQuestion = AgentQuestion(prompt: "继续吗？")
        #expect(!AssistantWelcomeState.isWelcome(asked))

        let awaitingApproval = TimelineDemoModel()
        awaitingApproval.agentApproval = AgentApproval(
            toolName: "terminal",
            summary: "允许下载 LUT？"
        )
        #expect(!AssistantWelcomeState.isWelcome(awaitingApproval))

        let finished = TimelineDemoModel()
        finished.agentOutcome = AgentOutcome(
            project: finished.project,
            sequenceID: finished.sequenceID,
            summary: "完成"
        )
        #expect(!AssistantWelcomeState.isWelcome(finished))

        let impostor = TimelineDemoModel()
        impostor.assistantMessages = [
            AssistantChatMessage(role: .assistant, text: "别的内容")
        ]
        #expect(!AssistantWelcomeState.isWelcome(impostor))
    }

    @Test("starter chips only produce a local draft prefill and never imply a send")
    func suggestionPrefill() {
        let suggestion = AssistantWelcomeSuggestion(
            label: "先看看素材能怎么剪",
            action: .draft("先看看现有素材和它们的内容，给我两个剪辑方案。")
        )
        #expect(suggestion.id == "先看看素材能怎么剪")
        #expect(suggestion.prefill == AssistantWelcomePrefill(
            draft: "先看看现有素材和它们的内容，给我两个剪辑方案。"
        ))
        #expect(suggestion.action.prefill.draft == suggestion.prefill.draft)
        #expect(!suggestion.prefill.draft.isEmpty)
        #expect(
            suggestion
                == AssistantWelcomeSuggestion(
                    label: "先看看素材能怎么剪",
                    action: .draft("先看看现有素材和它们的内容，给我两个剪辑方案。")
                )
        )
    }
}
