import AutoEdit
import EditTools
import Foundation
import TimelineCore

/// One agent candidate waiting for approval. Nothing touches the project until
/// the user applies it; applying is a single undo step.
public struct AgentEditCandidate: Identifiable, Sendable {
    public let id: UUID
    public let outcome: EditAgentOutcome

    public init(id: UUID = UUID(), outcome: EditAgentOutcome) {
        self.id = id
        self.outcome = outcome
    }

    public var sequence: Sequence? {
        outcome.project.sequences.first { $0.id == outcome.sequenceID }
    }

    public var summary: String {
        String(
            format: "%d 镜 · %.1fs · %d tokens",
            outcome.score?.shotCount ?? 0,
            sequence.map { EditTime.seconds($0.duration) } ?? 0,
            outcome.usage.totalTokens
        )
    }

    public var rankText: String {
        String(format: "%.3f", outcome.rank)
    }

    public var findings: [EditFinding] {
        outcome.findings
    }

    public var calls: [AgentStepCall] {
        outcome.steps.flatMap(\.calls)
    }

    public var didReachLimit: Bool {
        outcome.didReachLimit
    }
}

/// Result of a read-only planning pass. Applying still goes through the normal
/// cut pass; the plan itself never holds a mutated project.
public struct AgentEditPlan: Identifiable, Sendable {
    public let id: UUID
    public let instruction: String
    public let outcome: EditAgentOutcome

    public init(
        id: UUID = UUID(),
        instruction: String,
        outcome: EditAgentOutcome
    ) {
        self.id = id
        self.instruction = instruction
        self.outcome = outcome
    }

    public var text: String {
        outcome.summary.isEmpty ? "模型没有返回计划文本。" : outcome.summary
    }
}
