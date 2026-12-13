import EditTools
import Foundation

/// One tool exposed to the model. Arguments use the same schemas as
/// `docs/spec/agent-tools.yaml`; `ToolCatalog` owns those schemas.
public struct AgentToolDefinition: Codable, Sendable {
    public let name: String
    public let description: String
    public let parameters: JSONValue

    public init(name: String, description: String, parameters: JSONValue) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }

    public init(entry: ToolCatalog.Entry) {
        self.init(
            name: entry.name,
            description: entry.description,
            parameters: entry.parameters
        )
    }
}

public struct AgentToolCall: Codable, Sendable {
    public let id: String
    public let name: String
    public let arguments: JSONValue

    public init(id: String, name: String, arguments: JSONValue) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public struct AgentMessage: Codable, Sendable {
    public enum Role: String, Codable, Hashable, Sendable {
        case system
        case user
        case assistant
        case tool
    }

    public var role: Role
    public var content: String?
    public var toolCalls: [AgentToolCall]
    public var toolCallID: String?
    public var name: String?

    public init(
        role: Role,
        content: String? = nil,
        toolCalls: [AgentToolCall] = [],
        toolCallID: String? = nil,
        name: String? = nil
    ) {
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case role
        case content
        case toolCalls = "tool_calls"
        case toolCallID = "tool_call_id"
        case name
    }
}

public struct AgentUsage: Codable, Hashable, Sendable {
    public var promptTokens: Int
    public var completionTokens: Int
    public var totalTokens: Int

    public init(promptTokens: Int = 0, completionTokens: Int = 0, totalTokens: Int = 0) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
    }

    public static let zero = AgentUsage()

    public static func + (lhs: AgentUsage, rhs: AgentUsage) -> AgentUsage {
        AgentUsage(
            promptTokens: lhs.promptTokens + rhs.promptTokens,
            completionTokens: lhs.completionTokens + rhs.completionTokens,
            totalTokens: lhs.totalTokens + rhs.totalTokens
        )
    }

    public static func += (lhs: inout AgentUsage, rhs: AgentUsage) {
        lhs = lhs + rhs
    }

    private enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
    }
}

public struct AgentTurnResult: Codable, Sendable {
    public let message: AgentMessage
    public let usage: AgentUsage
    public let provider: String
    public let model: String
    public let finishReason: String?

    public init(
        message: AgentMessage,
        usage: AgentUsage,
        provider: String,
        model: String,
        finishReason: String? = nil
    ) {
        self.message = message
        self.usage = usage
        self.provider = provider
        self.model = model
        self.finishReason = finishReason
    }

    private enum CodingKeys: String, CodingKey {
        case message
        case usage
        case provider
        case model
        case finishReason = "finish_reason"
    }
}

public struct AgentCritique: Codable, Hashable, Sendable {
    public enum Verdict: String, Codable, Hashable, Sendable {
        case pass
        case revise
    }

    public let verdict: Verdict
    public let score: Int
    public let issues: [String]
    public let suggestions: [String]
    public let usage: AgentUsage
    public let provider: String
    public let model: String

    public init(
        verdict: Verdict,
        score: Int,
        issues: [String],
        suggestions: [String],
        usage: AgentUsage,
        provider: String,
        model: String
    ) {
        self.verdict = verdict
        self.score = score
        self.issues = issues
        self.suggestions = suggestions
        self.usage = usage
        self.provider = provider
        self.model = model
    }
}

/// One assistant turn. Streaming deltas are informational; the final result is
/// authoritative and identical to the non-streaming payload.
public enum AgentTurnEvent: Sendable {
    case delta(String)
    case done(AgentTurnResult)
}

/// Transport seam so the edit loop can be tested without a socket or a model.
public protocol AgentConversation: AnyObject {
    func turn(
        messages: [AgentMessage],
        tools: [AgentToolDefinition],
        onDelta: (@Sendable (String) -> Void)?
    ) throws -> AgentTurnResult
}
