import Foundation

public struct RecentProject: Identifiable, Codable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let openedAt: Date

    public var id: String { path }

    public init(path: String, name: String, openedAt: Date = .now) {
        self.path = path
        self.name = name
        self.openedAt = openedAt
    }
}

enum RecentProjectsStore {
    private static let key = "multimodal-nle.recent-projects"
    private static let limit = 8

    static func load() -> [RecentProject] {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return []
        }
        return (try? JSONDecoder().decode([RecentProject].self, from: data)) ?? []
    }

    static func remember(_ url: URL) -> [RecentProject] {
        var projects = load().filter { $0.path != url.path }
        projects.insert(
            RecentProject(path: url.path, name: url.lastPathComponent),
            at: 0
        )
        projects = Array(projects.prefix(limit))
        if let data = try? JSONEncoder().encode(projects) {
            UserDefaults.standard.set(data, forKey: key)
        }
        return projects
    }

    static func remove(_ project: RecentProject) -> [RecentProject] {
        let projects = load().filter { $0.path != project.path }
        if let data = try? JSONEncoder().encode(projects) {
            UserDefaults.standard.set(data, forKey: key)
        }
        return projects
    }
}
