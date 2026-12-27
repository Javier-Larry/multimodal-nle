import AppKit
import SwiftUI
import Testing
@testable import AppUI

@MainActor
@Suite("AI welcome capture")
struct AssistantWelcomeSnapshotTests {
    @Test("the welcome state renders with the hero orb inside the existing chat rail")
    func welcomeCapture() throws {
        let model = TimelineDemoModel()
        let fixture = makeDisconnectedSettings()
        defer {
            fixture.defaults.removePersistentDomain(forName: fixture.suiteName)
        }
        let settings = fixture.store
        let page = AssistantPage(model: model, settings: settings)
            .environment(\.agentOrbRenderMode, .still)
        let url = try HostedSnapshot.capture(
            page,
            size: CGSize(width: 1280, height: 800),
            name: "nucleus-ai-welcome.png"
        )
        let data = try Data(contentsOf: url)
        #expect(data.count > 50_000)
        #expect(AssistantWelcomeState.isWelcome(model))
    }
}
