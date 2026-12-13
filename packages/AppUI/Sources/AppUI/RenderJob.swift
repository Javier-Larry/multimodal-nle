import Foundation
import RenderPipeline

/// One export attempt shown in the deliver page. Jobs are persisted so the
/// queue and history survive an app restart; interrupted exports are marked
/// failed instead of pretending they resumed.
public struct RenderJob: Identifiable, Sendable, Equatable, Codable {
    public enum Status: String, Sendable, Equatable, Codable {
        case queued
        case exporting
        case done
        case failed
        case cancelled
    }

    public let id: UUID
    public let name: String
    public let url: URL
    public let preset: ExportPreset
    public var status: Status
    public var progress: Double
    public var message: String?

    public init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        preset: ExportPreset = .youtube,
        status: Status = .exporting,
        progress: Double = 0,
        message: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.preset = preset
        self.status = status
        self.progress = progress
        self.message = message
    }
}

/// Persists the last jobs in UserDefaults. Only status transitions and queue
/// edits write; per-frame progress stays in memory.
public struct RenderJobStore {
    public static let key = "com.multimodalnle.render-jobs"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [RenderJob] {
        guard let data = defaults.data(forKey: Self.key),
              var jobs = try? JSONDecoder().decode(
                  [RenderJob].self,
                  from: data
              ) else {
            return []
        }
        for index in jobs.indices where jobs[index].status == .exporting {
            jobs[index].status = .failed
            jobs[index].message = "上次导出被中断。"
        }
        return jobs
    }

    public func save(_ jobs: [RenderJob]) {
        guard let data = try? JSONEncoder().encode(Array(jobs.prefix(20))) else {
            return
        }
        defaults.set(data, forKey: Self.key)
    }
}
