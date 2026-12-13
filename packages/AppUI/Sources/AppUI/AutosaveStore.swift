import Foundation
import RenderPipeline

/// Crash-recovery autosave. It writes the same `.mnle` document format as an
/// explicit save, so recovering is just loading a project. It never overwrites
/// the user's file.
public struct AutosaveStore: Sendable {
    public static let defaultDirectory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("MultimodalNLE", isDirectory: true)
        .appendingPathComponent("Recovery", isDirectory: true)

    public let fileURL: URL

    public init(directory: URL = AutosaveStore.defaultDirectory) {
        self.fileURL = directory.appendingPathComponent("autosave.mnle")
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    public func save(_ document: ProjectDocument) throws {
        try ProjectDocumentStore.save(document, to: fileURL)
    }

    public func load() throws -> LoadedProjectDocument? {
        guard exists else { return nil }
        return try ProjectDocumentStore.load(from: fileURL)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
