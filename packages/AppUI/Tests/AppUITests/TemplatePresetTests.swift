import AutoEdit
import EditTools
import Foundation
import Testing
@testable import AppUI

@Suite("Template presets")
struct TemplatePresetTests {
    @Test("presets round-trip through user defaults")
    func roundTrip() {
        let suiteName = "template-presets-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
        let store = TemplatePresetStore(defaults: defaults)
        #expect(store.load().isEmpty)
        let preset = TemplatePreset(
            name: "测评快剪",
            template: .review,
            title: "相机测评",
            hostName: "小林",
            tagline: "",
            style: .cinematic,
            pacing: .fastCut,
            durationSeconds: 20,
            typewriterTitle: true,
            subtitles: true,
            duckMusic: false
        )
        store.save([preset])
        let loaded = store.load()
        #expect(loaded == [preset])
        #expect(loaded.first?.template == .review)
        #expect(loaded.first?.subtitles == true)
        defaults.removePersistentDomain(forName: suiteName)
    }
}
