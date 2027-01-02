import Foundation
import Testing
@testable import AppUI

struct DSHWebWorkspaceTests {
    @Test("fresh Harness home gets one private default workspace")
    func seedWorkspace() throws {
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-dsh-workspace-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }
        try DSHWebRuntime.seedDefaultWorkspaceIfNeeded(support: support)
        let registry = support.appendingPathComponent("storages/workspace.json")
        let data = try Data(contentsOf: registry)
        let root = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let global = try #require(root["global"] as? [String: Any])
        let tables = try #require(root["tables"] as? [String: Any])
        let workspaces = try #require(tables["workspaces"] as? [String: Any])
        let environments = try #require(tables["environments"] as? [String: Any])
        #expect(global["initialized"] as? Bool == true)
        #expect(workspaces.count == 1)
        #expect(environments.count == 1)
        #expect(
            FileManager.default.fileExists(
                atPath: support.appendingPathComponent("Workspace").path
            )
        )
        // A second launch must not replace the workspace the user already has.
        let original = try String(contentsOf: registry, encoding: .utf8)
        try DSHWebRuntime.seedDefaultWorkspaceIfNeeded(support: support)
        #expect(try String(contentsOf: registry, encoding: .utf8) == original)
    }
}
