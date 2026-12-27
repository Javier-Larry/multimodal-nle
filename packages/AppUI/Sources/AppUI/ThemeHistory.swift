import AutoEdit
import Foundation
import TimelineCore

public struct ThemeHistoryEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let prompt: String
    public let candidate: ThemeAssistantCandidate

    public init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        prompt: String,
        candidate: ThemeAssistantCandidate
    ) {
        self.id = id
        self.createdAt = createdAt
        self.prompt = prompt
        self.candidate = candidate
    }
}

public struct ThemeHistoryStore {
    public static let key = "com.multimodalnle.theme-history"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [ThemeHistoryEntry] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([ThemeHistoryEntry].self, from: data))
            ?? []
    }

    public func save(_ entries: [ThemeHistoryEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
