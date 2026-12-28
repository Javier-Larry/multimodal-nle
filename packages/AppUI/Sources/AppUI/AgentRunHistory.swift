import Foundation
import TimelineCore

/// One completed run of the unified AI agent. It keeps the edited project
/// snapshot so a run stays viewable/applicable after page switches and app
/// restarts. Only successful runs (a candidate was produced) are recorded.
public struct AgentRunRecord: Codable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let prompt: String
    public let title: String
    public let summary: String
    public let sequenceID: SequenceID
    public let timelineVersion: Int
    public let gatePassed: Bool
    public let findingCount: Int
    public let project: Project

    public init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        prompt: String,
        title: String,
        summary: String,
        sequenceID: SequenceID,
        timelineVersion: Int,
        gatePassed: Bool,
        findingCount: Int,
        project: Project
    ) {
        self.id = id
        self.createdAt = createdAt
        self.prompt = prompt
        self.title = title
        self.summary = summary
        self.sequenceID = sequenceID
        self.timelineVersion = timelineVersion
        self.gatePassed = gatePassed
        self.findingCount = findingCount
        self.project = project
    }

    public var sequence: Sequence? {
        project.sequences.first { $0.id == sequenceID }
    }
}

public struct AgentRunHistoryStore {
    public static let key = "com.multimodalnle.agent-run-history"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [AgentRunRecord] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([AgentRunRecord].self, from: data))
            ?? []
    }

    public func save(_ records: [AgentRunRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
