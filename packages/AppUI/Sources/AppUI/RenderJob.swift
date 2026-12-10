import Foundation

/// One export attempt shown in the deliver page. Jobs are in-memory only.
public struct RenderJob: Identifiable, Sendable, Equatable {
    public enum Status: String, Sendable, Equatable {
        case exporting
        case done
        case failed
    }

    public let id: UUID
    public let name: String
    public let url: URL
    public var status: Status
    public var progress: Double
    public var message: String?

    public init(
        id: UUID = UUID(),
        name: String,
        url: URL,
        status: Status = .exporting,
        progress: Double = 0,
        message: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.status = status
        self.progress = progress
        self.message = message
    }
}
