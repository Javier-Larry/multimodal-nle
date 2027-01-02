import AutoEdit
import Foundation
import Testing
@testable import AppUI

/// Opt-in smoke: launches the real local DeepSeek Harness web runtime and its
/// bundled MCP helper. Set `NLE_TEST_DSH=1` after packaging or installing the
/// npm runtime under `tools/.cache/dsh-npm-probe`.
@MainActor
struct DSHWebControllerSmokeTests {
    @Test(
        "local DSH web runtime starts and reaches ready",
        .enabled(if: ProcessInfo.processInfo.environment["NLE_TEST_DSH"] == "1")
    )
    func starts() async throws {
        let model = TimelineDemoModel()
        let support = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-dsh-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }
        let controller = DSHWebController(supportDirectory: support)
        controller.ensureStarted(apiKey: "", model: model)
        defer { controller.shutdown() }
        let deadline = Date().addingTimeInterval(40)
        while controller.state == .starting, Date() < deadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(
            controller.state == .ready,
            "DSH failed: \(controller.statusMessage)"
        )
        #expect(controller.statusMessage.contains("已连接"))
        // The web view must have begun loading the tokenized loopback URL.
        let loadDeadline = Date().addingTimeInterval(10)
        while controller.webView.url?.host != "127.0.0.1", Date() < loadDeadline {
            try await Task.sleep(for: .milliseconds(200))
        }
        #expect(controller.webView.url?.host == "127.0.0.1")
        var pageTitle = ""
        let titleDeadline = Date().addingTimeInterval(15)
        while pageTitle.isEmpty, Date() < titleDeadline {
            if let value = try? await controller.webView.evaluateJavaScript("document.title"),
               let text = value as? String {
                pageTitle = text
            }
            if pageTitle.isEmpty {
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        #expect(!pageTitle.isEmpty)
        controller.shutdown()
        #expect(controller.state == .idle)
    }
}
