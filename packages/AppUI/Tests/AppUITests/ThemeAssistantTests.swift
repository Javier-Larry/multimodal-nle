import AutoEdit
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("Theme assistant")
@MainActor
struct ThemeAssistantTests {
    private func time(_ seconds: Double) -> RationalTime {
        guard let value = EditTime.time(seconds: seconds, denominator: 1000) else {
            fatalError("invalid test time")
        }
        return value
    }

    @Test("theme target uses local material duration, with an optional explicit target")
    func targetDuration() throws {
        let visuals = [
            MediaAsset(
                url: URL(fileURLWithPath: "/tmp/a.mov"),
                duration: time(4)
            ),
            MediaAsset(
                url: URL(fileURLWithPath: "/tmp/b.jpg"),
                duration: time(3),
                kind: .image
            )
        ]
        let automatic = try #require(
            TimelineDemoModel.themeTarget(requested: nil, visuals: visuals)
        )
        #expect(EditTime.seconds(automatic) == 7)
        let explicit = try #require(
            TimelineDemoModel.themeTarget(requested: 15, visuals: visuals)
        )
        #expect(EditTime.seconds(explicit) == 15)
        let huge = [
            MediaAsset(
                url: URL(fileURLWithPath: "/tmp/long.mov"),
                duration: time(180)
            )
        ]
        let capped = try #require(
            TimelineDemoModel.themeTarget(requested: nil, visuals: huge)
        )
        #expect(EditTime.seconds(capped) == 120)
    }

    @Test("theme mode requires local visuals before any model call")
    func missingVisuals() async {
        let model = TimelineDemoModel()
        await model.generateThemeAssistant(
            ThemeAssistantRequest(
                prompt: "雨夜城市",
                musicAssetID: nil,
                provider: LLMProviderSettings(kind: .deepseek),
                apiKey: "sk-test"
            )
        )
        #expect(model.themeCandidate == nil)
        #expect(model.assistantError?.contains("已导入") == true)
    }

    @Test("theme mode requires an imported music track and never downloads one")
    func missingMusic() async throws {
        let model = TimelineDemoModel()
        let assetID = AssetID()
        model.assetURLs[assetID] = URL(fileURLWithPath: "/tmp/theme-rain.mov")
        model.assetDurations[assetID] = time(4)
        model.assetKinds[assetID] = .video

        await model.generateThemeAssistant(
            ThemeAssistantRequest(
                prompt: "雨夜城市",
                musicAssetID: nil,
                provider: LLMProviderSettings(kind: .deepseek),
                apiKey: "sk-test"
            )
        )
        #expect(model.themeCandidate == nil)
        #expect(model.assistantError?.contains("配乐") == true)
        #expect(model.assistantError?.contains("不会自动下载") == true)
    }

    @Test("theme mode has its own welcome suggestions and prefill only")
    func welcomeSuggestions() {
        let suggestions = AssistantWelcomeState.suggestions(for: .theme)
        #expect(suggestions.count == 2)
        #expect(suggestions.allSatisfy { $0.action.prefill.mode == .theme })
        #expect(
            suggestions.contains {
                $0.action.prefill.draft.contains("不要字幕")
            }
        )
        #expect(
            suggestions.contains {
                $0.action.prefill.draft.contains("带字幕")
            }
        )
    }
}
