import EditTools
import Foundation
import TimelineCore

public struct EditAgent {
    public let conversation: AgentConversation

    public init(conversation: AgentConversation) {
        self.conversation = conversation
    }

    public func run(_ request: EditAgentRequest) throws -> EditAgentOutcome {
        try EditAgentSession(request: request, conversation: conversation)
            .send(request.instruction)
    }

    /// Runs the same instruction several times from the same base project and
    /// ranks the results with the deterministic evaluator. Cloud calls cost
    /// tokens per candidate; the caller decides how many to request.
    public func candidates(
        _ request: EditAgentRequest,
        count: Int
    ) throws -> [EditAgentOutcome] {
        guard count > 0 else { return [] }
        var outcomes: [EditAgentOutcome] = []
        for _ in 0..<count {
            outcomes.append(try run(request))
        }
        return outcomes.sorted { $0.rank > $1.rank }
    }
}
