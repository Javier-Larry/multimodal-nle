import Testing
@testable import AppUI

@MainActor
@Suite("Agent orb model state")
struct AgentOrbModelStateTests {
    @Test("the orb mirrors real stage and error flags")
    func activityFromModel() {
        let model = TimelineDemoModel()
        #expect(model.agentOrbActivity == .idle)

        model.agentStage = "连接 DeepSeek…"
        #expect(model.agentOrbActivity == .working)
        model.agentStreamingText = "正在整理时间线"
        #expect(model.agentOrbActivity == .streaming)
        model.agentStage = nil
        model.agentStreamingText = ""
        model.agentError = "网络超时"
        #expect(model.agentOrbActivity == .attention)
        model.agentError = nil
        #expect(model.agentOrbActivity == .idle)

        model.assistantStage = "准备素材…"
        #expect(model.agentOrbActivity == .working)
        model.assistantStage = nil
        model.assistantError = "没有素材"
        #expect(model.agentOrbActivity == .attention)
    }

    @Test("the welcome state is only the untouched seeded greeting")
    func welcomeState() {
        let model = TimelineDemoModel()
        let originalCount = model.assistantMessages.count
        #expect(AssistantWelcomeState.isWelcome(model))
        #expect(model.assistantMessages.count == originalCount)
        _ = AssistantWelcomeState.suggestions(for: .agent)
        #expect(model.assistantMessages.count == originalCount)

        model.appendAssistantMessage(.user, "剪成 30 秒")
        #expect(!AssistantWelcomeState.isWelcome(model))

        let fresh = TimelineDemoModel()
        fresh.agentStage = "思考中"
        #expect(!AssistantWelcomeState.isWelcome(fresh))

        let errored = TimelineDemoModel()
        errored.agentError = "失败"
        #expect(!AssistantWelcomeState.isWelcome(errored))

        let impostor = TimelineDemoModel()
        impostor.assistantMessages = [
            AssistantChatMessage(role: .assistant, text: "别的内容")
        ]
        #expect(!AssistantWelcomeState.isWelcome(impostor))
    }

    @Test("starter suggestions only describe local prefills")
    func suggestions() {
        let agent = AssistantWelcomeState.suggestions(for: .agent)
        let template = AssistantWelcomeState.suggestions(for: .template)
        let free = AssistantWelcomeState.suggestions(for: .free)
        #expect(agent.count == 3)
        #expect(template.count == 3)
        #expect(free.count == 3)
        #expect(agent.first?.action == .agentPlan(
            instruction: "先看当前时间线，给我一个具体、可执行的剪辑计划。"
        ))
        if case let .template(kind, title)? = template.first?.action {
            #expect(kind == .review)
            #expect(!title.isEmpty)
        } else {
            Issue.record("expected a template prefill")
        }
        if case let .theme(theme)? = free.first?.action {
            #expect(!theme.isEmpty)
        } else {
            Issue.record("expected a theme prefill")
        }
    }

    @Test("starter chips become pure local prefills and never imply a send")
    func prefills() {
        let plan = AssistantWelcomeSuggestion(
            label: "计划",
            action: .agentPlan(instruction: "先看当前时间线")
        ).action.prefill
        #expect(plan == AssistantWelcomePrefill(
            mode: .agent,
            agentMode: .plan,
            template: nil,
            title: nil,
            theme: nil,
            draft: "先看当前时间线"
        ))

        let cut = AssistantWelcomeSuggestion(
            label: "开剪",
            action: .agentCut(instruction: "把节奏剪紧")
        ).action.prefill
        #expect(cut.mode == .agent)
        #expect(cut.agentMode == .cut)
        #expect(cut.draft == "把节奏剪紧")

        let template = AssistantWelcomeSuggestion(
            label: "测评",
            action: .template(.review, title: "相机测评：色彩与快门")
        ).action.prefill
        #expect(template.mode == .template)
        #expect(template.template == .review)
        #expect(template.title == "相机测评：色彩与快门")
        #expect(template.draft == "用测评模板剪一条视频")
        #expect(template.agentMode == nil)

        let theme = AssistantWelcomeSuggestion(
            label: "科技感",
            action: .theme("蓝色、冷静的科技感")
        ).action.prefill
        #expect(theme.mode == .free)
        #expect(theme.theme == "蓝色、冷静的科技感")
        #expect(theme.draft == "按这个主题剪一条成片")
        #expect(theme.title == nil)

        let all = [
            AssistantPage.PageMode.agent,
            .template,
            .free
        ].flatMap { AssistantWelcomeState.suggestions(for: $0) }
        #expect(all.count == 9)
        for suggestion in all {
            let prefill = suggestion.action.prefill
            #expect(!prefill.draft.isEmpty)
            #expect(!prefill.mode.rawValue.isEmpty)
        }
    }
}
