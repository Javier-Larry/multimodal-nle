import AutoEdit
import Foundation

extension TimelineDemoModel {
    /// Mirrors the real assistant/agent flags. No progress is inferred from
    /// localised stage text, so review and template work light the same signal.
    var agentOrbActivity: AgentOrbActivity {
        if agentStage != nil || assistantStage != nil {
            return agentStreamingText.isEmpty ? .working : .streaming
        }
        if agentError != nil || assistantError != nil {
            return .attention
        }
        return .idle
    }
}

struct AssistantWelcomeSuggestion: Identifiable, Equatable {
    enum Action: Equatable {
        case agentPlan(instruction: String)
        case agentCut(instruction: String)
        case template(EditTemplateKind, title: String)
        case theme(String)
        case themeReel(prompt: String)
    }

    let label: String
    let action: Action

    var id: String { label }
}

/// Pure result of choosing a starter chip. The view only copies these values
/// into local controls; no model call or timeline mutation can happen here.
struct AssistantWelcomePrefill: Equatable {
    let mode: AssistantPage.PageMode
    let agentMode: EditAgentMode?
    let template: EditTemplateKind?
    let title: String?
    let theme: String?
    let draft: String
}

extension AssistantWelcomeSuggestion.Action {
    var prefill: AssistantWelcomePrefill {
        switch self {
        case let .agentPlan(instruction):
            AssistantWelcomePrefill(
                mode: .agent,
                agentMode: .plan,
                template: nil,
                title: nil,
                theme: nil,
                draft: instruction
            )
        case let .agentCut(instruction):
            AssistantWelcomePrefill(
                mode: .agent,
                agentMode: .cut,
                template: nil,
                title: nil,
                theme: nil,
                draft: instruction
            )
        case let .template(kind, title):
            AssistantWelcomePrefill(
                mode: .template,
                agentMode: nil,
                template: kind,
                title: title,
                theme: nil,
                draft: "用\(kind.displayName)模板剪一条视频"
            )
        case let .theme(theme):
            AssistantWelcomePrefill(
                mode: .free,
                agentMode: nil,
                template: nil,
                title: nil,
                theme: theme,
                draft: "按这个主题剪一条成片"
            )
        case let .themeReel(prompt):
            AssistantWelcomePrefill(
                mode: .theme,
                agentMode: nil,
                template: nil,
                title: nil,
                theme: nil,
                draft: prompt
            )
        }
    }
}

@MainActor
enum AssistantWelcomeState {
    /// The seeded greeting is the only message until the first request. A hero
    /// may stand in for it only while no real conversation or candidate exists.
    static func isWelcome(_ model: TimelineDemoModel) -> Bool {
        model.assistantMessages.count == 1
            && model.assistantMessages.first?.role == .assistant
            && model.assistantMessages.first?.text == TimelineDemoModel.seedAssistantGreeting
            && model.agentStage == nil
            && model.assistantStage == nil
            && model.agentError == nil
            && model.assistantError == nil
            && model.agentStreamingText.isEmpty
            && model.agentPlan == nil
            && model.agentCandidates.isEmpty
            && model.assistantCandidate == nil
            && model.templateCandidate == nil
            && model.themeCandidate == nil
            && model.agentReview == nil
    }

    static func suggestions(
        for mode: AssistantPage.PageMode
    ) -> [AssistantWelcomeSuggestion] {
        switch mode {
        case .agent: agentSuggestions
        case .template: templateSuggestions
        case .free: freeSuggestions
        case .theme: themeSuggestions
        }
    }

    private static var themeSuggestions: [AssistantWelcomeSuggestion] {
        [
            AssistantWelcomeSuggestion(
                label: "用本地素材剪一条带字幕的主题短片",
                action: .themeReel(
                    prompt: "用这些素材剪一条带字幕的主题短片，配一段与主题相符的本地音乐，节奏参考影视飓风。"
                )
            ),
            AssistantWelcomeSuggestion(
                label: "用本地素材做一条纯风光氛围片",
                action: .themeReel(
                    prompt: "用这些素材剪一条纯风光氛围短片，不要字幕，配一段有意境的纯音乐，节奏舒缓。"
                )
            )
        ]
    }

    private static var agentSuggestions: [AssistantWelcomeSuggestion] {
        [
            AssistantWelcomeSuggestion(
                label: "先给当前时间线一个计划",
                action: .agentPlan(
                    instruction: "先看当前时间线，给我一个具体、可执行的剪辑计划。"
                )
            ),
            AssistantWelcomeSuggestion(
                label: "去掉停顿，保留高光",
                action: .agentCut(
                    instruction: "去掉停顿和重复，把节奏剪紧，保留高光。"
                )
            ),
            AssistantWelcomeSuggestion(
                label: "剪成 30 秒轻快短片",
                action: .agentCut(
                    instruction: "把当前素材剪成 30 秒以内的轻快短片，开头要有钩子。"
                )
            )
        ]
    }

    private static var templateSuggestions: [AssistantWelcomeSuggestion] {
        [
            AssistantWelcomeSuggestion(
                label: "做一条相机测评",
                action: .template(.review, title: "相机测评：色彩与快门")
            ),
            AssistantWelcomeSuggestion(
                label: "把旅行剪成 Vlog",
                action: .template(.vlog, title: "周末漫游 Vlog")
            ),
            AssistantWelcomeSuggestion(
                label: "做一条教程视频",
                action: .template(.tutorial, title: "三分钟上手教程")
            )
        ]
    }

    private static var freeSuggestions: [AssistantWelcomeSuggestion] {
        [
            AssistantWelcomeSuggestion(
                label: "蓝色、冷静的科技感",
                action: .theme("蓝色、冷静的科技感")
            ),
            AssistantWelcomeSuggestion(
                label: "30 秒高能预告",
                action: .theme("30 秒高能预告")
            ),
            AssistantWelcomeSuggestion(
                label: "温暖治愈的周末",
                action: .theme("温暖治愈的周末")
            )
        ]
    }
}
