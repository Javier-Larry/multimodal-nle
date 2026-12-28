import AutoEdit
import Foundation

extension AgentOrbActivity {
    /// Pure derivation from the model's flags. Asking wins because a pending
    /// question or approval is the one moment the user must act on; an error
    /// only shows when the run is no longer live, so a retried error never
    /// masks active work.
    static func resolve(
        isAsking: Bool,
        hasStage: Bool,
        hasStreamingText: Bool,
        hasError: Bool
    ) -> AgentOrbActivity {
        if isAsking {
            return .asking
        }
        if hasStage {
            return hasStreamingText ? .streaming : .working
        }
        if hasError {
            return .attention
        }
        return .idle
    }
}

extension TimelineDemoModel {
    /// Mirrors the real agent flags. No progress is inferred from localised
    /// stage text, so review and template work light the same signal.
    var agentOrbActivity: AgentOrbActivity {
        AgentOrbActivity.resolve(
            isAsking: agentQuestion != nil || agentApproval != nil,
            hasStage: agentStage != nil,
            hasStreamingText: !agentStreamingText.isEmpty,
            hasError: agentError != nil
        )
    }
}

struct AssistantWelcomeSuggestion: Identifiable, Equatable {
    /// Starter chips only pre-fill the composer's draft text; they never send.
    enum Action: Equatable {
        case draft(String)
    }

    let label: String
    let action: Action

    var id: String { label }

    var prefill: AssistantWelcomePrefill { action.prefill }
}

/// Pure result of choosing a starter chip. The view only copies this text into
/// the composer draft; no model call or timeline mutation can happen here.
struct AssistantWelcomePrefill: Equatable {
    let draft: String
}

extension AssistantWelcomeSuggestion.Action {
    var prefill: AssistantWelcomePrefill {
        switch self {
        case let .draft(text):
            AssistantWelcomePrefill(draft: text)
        }
    }
}

@MainActor
enum AssistantWelcomeState {
    /// The seeded greeting is the only message until the first request. Any
    /// real agent activity (stage, stream, error, pending question/approval, or
    /// finished outcome) replaces the hero.
    static func isWelcome(_ model: TimelineDemoModel) -> Bool {
        model.assistantMessages.count == 1
            && model.assistantMessages.first?.role == .assistant
            && model.assistantMessages.first?.text == TimelineDemoModel.seedAssistantGreeting
            && model.agentStage == nil
            && model.agentError == nil
            && model.agentStreamingText.isEmpty
            && model.agentQuestion == nil
            && model.agentApproval == nil
            && model.agentOutcome == nil
    }
}
