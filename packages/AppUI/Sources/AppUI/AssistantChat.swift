import Foundation

/// One bubble in the single AI conversation. The assistant's final reply is
/// committed here only when the agent run finishes; streaming tokens are shown
/// from `agentStreamingText` meanwhile.
public struct AssistantChatMessage: Identifiable, Hashable, Sendable {
    public enum Role: String, Hashable, Sendable {
        case user
        case assistant
    }

    public let id: UUID
    public let role: Role
    public let text: String

    public init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

/// One tool call in the live step log of the current run.
public struct AgentToolEvent: Identifiable, Hashable, Sendable {
    public enum State: String, Hashable, Sendable {
        case running
        case succeeded
        case failed
    }

    public let id: UUID
    public let name: String
    public let preview: String
    public var state: State
    public var message: String

    public init(
        id: UUID = UUID(),
        name: String,
        preview: String,
        state: State = .running,
        message: String = ""
    ) {
        self.id = id
        self.name = name
        self.preview = preview
        self.state = state
        self.message = message
    }
}
