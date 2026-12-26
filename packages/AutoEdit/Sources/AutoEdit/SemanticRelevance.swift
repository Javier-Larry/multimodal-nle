import EditTools
import Foundation
import TimelineCore

/// Semantic relevance of a set of retrieved scenes to a natural-language
/// query. Relevance is normalized from cosine similarity to 0...1, matching
/// the visual relevance already exposed by `NarrativeScore`.
public struct SemanticRelevanceResult: Codable, Hashable, Sendable {
    public let query: String
    public let matches: [SemanticMatch]
    public let meanCosine: Double
    public let relevance: Double

    public init(
        query: String,
        matches: [SemanticMatch],
        meanCosine: Double,
        relevance: Double
    ) {
        self.query = query
        self.matches = matches
        self.meanCosine = meanCosine
        self.relevance = relevance
    }
}

public enum SemanticRelevanceEvaluator {
    /// Normalizes cosine similarity into the 0...1 relevance scale used by
    /// narrative and structural gates.
    public static func relevance(meanCosine: Double) -> Double {
        guard meanCosine.isFinite else { return 0 }
        return min(1, max(0, (meanCosine + 1) / 2))
    }

    /// Scores explicit matches. Returns nil when there is nothing to score.
    public static func evaluate(
        query: String,
        matches: [SemanticMatch]
    ) -> SemanticRelevanceResult? {
        guard !matches.isEmpty else { return nil }
        let scores = matches.map(\.score).filter(\.isFinite)
        guard !scores.isEmpty else { return nil }
        let mean = scores.reduce(0, +) / Double(scores.count)
        return SemanticRelevanceResult(
            query: query,
            matches: matches,
            meanCosine: mean,
            relevance: relevance(meanCosine: mean)
        )
    }

    /// Searches through an injected sidecar closure. Any transport, server,
    /// or unavailable-sidecar error returns nil instead of blocking the edit.
    public static func evaluate(
        query: String,
        topK: Int = 12,
        search: (String, Int) throws -> [SemanticMatch]
    ) -> SemanticRelevanceResult? {
        guard let matches = try? search(query, topK) else { return nil }
        return evaluate(query: query, matches: matches)
    }

    /// Convenience for callers with an optional client. A nil client or an
    /// unreachable sidecar yields nil.
    public static func evaluate(
        query: String,
        topK: Int = 12,
        client: SemanticClient?
    ) -> SemanticRelevanceResult? {
        guard let client else { return nil }
        return evaluate(query: query, topK: topK) { query, topK in
            try client.search(query: query, topK: topK)
        }
    }
}
