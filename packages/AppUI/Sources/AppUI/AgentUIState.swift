import Foundation
import TimelineCore

/// UI-facing projection of a question the agent asked. AppUI keeps its own
/// value types so views never depend on the runtime's concrete wire types.
public struct AgentQuestion: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let prompt: String
    public let options: [String]
    public let allowsFreeText: Bool
    public let allowsSkip: Bool

    public init(
        id: UUID = UUID(),
        prompt: String,
        options: [String] = [],
        allowsFreeText: Bool = true,
        allowsSkip: Bool = true
    ) {
        self.id = id
        self.prompt = prompt
        self.options = options
        self.allowsFreeText = allowsFreeText
        self.allowsSkip = allowsSkip
    }
}

public struct AgentApproval: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let toolName: String
    public let summary: String
    public let detail: String

    public init(
        id: UUID = UUID(),
        toolName: String,
        summary: String,
        detail: String = ""
    ) {
        self.id = id
        self.toolName = toolName
        self.summary = summary
        self.detail = detail
    }
}

/// Candidate produced by one completed agent run. It is not applied until the
/// user chooses to; applying takes a snapshot so undo reverts the whole run.
public struct AgentOutcome: Sendable {
    public let project: Project
    public let sequenceID: SequenceID
    public let summary: String
    public let findings: [String]
    public let gatePassed: Bool
    public let steps: Int
    public let prompt: String
    public let toolCallCount: Int

    public init(
        project: Project,
        sequenceID: SequenceID,
        summary: String,
        findings: [String] = [],
        gatePassed: Bool = true,
        steps: Int = 0,
        toolCallCount: Int = 0,
        prompt: String = ""
    ) {
        self.project = project
        self.sequenceID = sequenceID
        self.summary = summary
        self.findings = findings
        self.gatePassed = gatePassed
        self.steps = steps
        self.toolCallCount = toolCallCount
        self.prompt = prompt
    }
}
