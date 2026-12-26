import Foundation

public struct AgentWebSearchQuery: Hashable, Sendable {
    public let query: String
    public let count: Int
    public let needContent: Bool

    public init(query: String, count: Int = 5, needContent: Bool = false) {
        self.query = query
        self.count = count
        self.needContent = needContent
    }
}

public struct AgentWebSearchHit: Codable, Hashable, Sendable {
    public let title: String
    public let url: String
    public let snippet: String
    public let summary: String
    public let content: String?
    public let siteName: String?
    public let date: String?
    public let authority: Int?
    public let rerankScore: Double?

    public init(
        title: String,
        url: String,
        snippet: String = "",
        summary: String = "",
        content: String? = nil,
        siteName: String? = nil,
        date: String? = nil,
        authority: Int? = nil,
        rerankScore: Double? = nil
    ) {
        self.title = title
        self.url = url
        self.snippet = snippet
        self.summary = summary
        self.content = content
        self.siteName = siteName
        self.date = date
        self.authority = authority
        self.rerankScore = rerankScore
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case url
        case snippet
        case summary
        case content
        case siteName = "site_name"
        case date
        case authority
        case rerankScore = "rerank_score"
    }
}

public struct AgentWebSearchResult: Codable, Hashable, Sendable {
    public let query: String
    public let results: [AgentWebSearchHit]

    public init(query: String, results: [AgentWebSearchHit]) {
        self.query = query
        self.results = results
    }
}

/// Bridges the synchronous agent host-tool call into the sidecar's
/// `web_search` method. The agent runs one session serially, so the client is
/// never used concurrently.
public final class AgentWebSearchBridge: @unchecked Sendable {
    private let client: AgentClient
    private let apiKey: String
    private let baseURL: String

    public init(
        client: AgentClient,
        apiKey: String,
        baseURL: String = "https://api.deepseek.com/v1"
    ) {
        self.client = client
        self.apiKey = apiKey
        self.baseURL = baseURL
    }

    public func search(_ query: AgentWebSearchQuery) throws -> AgentWebSearchResult {
        try client.webSearch(
            query: query,
            apiKey: apiKey,
            baseURL: baseURL
        )
    }
}
