// swiftlint:disable type_body_length
import AutoEdit
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("AI assistant")
@MainActor
struct AssistantTests {
    @Test("DeepSeek connection persists the key and survives a failed retry")
    func settingsStore() {
        let suiteName = "assistant-tests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
        let secrets = InMemorySecretStore()
        let store = LLMSettingsStore(defaults: defaults, secrets: secrets)

        #expect(store.kind == .deepseek)
        #expect(LLMProviderKind.appSupportedKinds == [.deepseek])
        #expect(store.model == LLMProviderKind.deepseek.defaultModel)
        #expect(store.baseURL == LLMProviderKind.deepseek.defaultBaseURL)
        #expect(!store.isReady)
        #expect(store.statusText == "未连接")

        store.beginVerification()
        #expect(store.isVerifying)
        #expect(store.statusText == "正在验证…")
        store.failVerification("network down")
        #expect(!store.isVerifying)
        #expect(store.verificationError == "network down")
        #expect(store.statusText == "验证失败")
        #expect(!store.isReady)
        #expect(store.acceptVerifiedKey("sk-test"))
        #expect(store.hasKey)
        #expect(store.cloudEnabled)
        #expect(store.isReady)
        #expect(store.statusText == "已连接 DeepSeek")
        #expect(store.deepSeekAPIKey == "sk-test")

        let restored = LLMSettingsStore(defaults: defaults, secrets: secrets)
        #expect(restored.kind == .deepseek)
        #expect(restored.hasKey)
        #expect(restored.cloudEnabled)
        #expect(restored.isReady)
        // A failed attempt must not discard the key that already works.
        restored.beginVerification()
        restored.failVerification("new key rejected")
        #expect(restored.isReady)
        #expect(restored.apiKey == "sk-test")
        #expect(restored.verificationError == "new key rejected")
        #expect(restored.acceptVerifiedKey("sk-next"))
        #expect(restored.apiKey == "sk-next")
        #expect(restored.verificationError == nil)
        restored.clearKey()
        #expect(!restored.hasKey)
        #expect(!restored.isReady)
        #expect(!restored.cloudEnabled)
        #expect(restored.apiKey == nil)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test("the preview drops a stored local or third-party provider selection")
    func legacyProviderMigration() {
        let suiteName = "assistant-migration-tests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set("ollama", forKey: "llm.provider.kind")
        defaults.set("llama3.2", forKey: "llm.provider.model")
        defaults.set("http://localhost:11434/v1", forKey: "llm.provider.baseURL")
        defaults.set(true, forKey: "llm.provider.cloudEnabled")
        defaults.set(false, forKey: "llm.provider.includeImages")
        let secrets = InMemorySecretStore()
        #expect(secrets.write("sk-legacy-ollama", account: "ollama"))
        let store = LLMSettingsStore(defaults: defaults, secrets: secrets)

        #expect(store.kind == .deepseek)
        #expect(store.model == LLMProviderKind.deepseek.defaultModel)
        #expect(store.baseURL == LLMProviderKind.deepseek.defaultBaseURL)
        #expect(!store.hasKey)
        #expect(!store.cloudEnabled)
        #expect(!store.isReady)
        #expect(!store.includeImages)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test("cloud-disabled requests describe how to enable cloud calls")
    func cloudDisabledMessage() {
        #expect(
            AssistantError.cloudDisabled.errorDescription?.contains("DeepSeek")
                == true
        )
        let request = AssistantRequest(
            theme: "t",
            style: .vlog,
            pacing: .moderate,
            targetSeconds: 10,
            provider: LLMProviderSettings(kind: .deepseek),
            apiKey: "sk",
            allowCloud: false
        )
        #expect(!request.allowCloud)
    }

    private func makeGeneratedCandidate() throws -> AssistantCandidate? {
        let assetID = AssetID()
        let url = URL(fileURLWithPath: "/tmp/assistant-generated.mov")
        guard let duration = EditTime.time(seconds: 4),
              let range = try? TimeRange(start: .zero, end: duration) else {
            return nil
        }
        let clip = try Clip(
            assetID: assetID,
            sourceRange: range,
            destRange: range
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "AI 生成", tracks: [track])
        let plan = try EditPlan(
            name: "AI 生成",
            targetDuration: duration,
            shots: [
                EditPlanShot(
                    assetID: assetID,
                    sourceIn: .zero,
                    duration: duration
                )
            ],
            music: nil,
            seed: 0
        )
        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: EditScoreContext(
                style: .energetic,
                pacing: .fastCut,
                frameRate: try RationalTime(num: 30, den: 1),
                beats: nil
            )
        )
        return AssistantCandidate(
            plan: plan,
            sequence: sequence,
            score: score,
            assets: [assetID: url],
            durations: [assetID: duration],
            provider: "local",
            model: "test",
            storyboardFrames: 0,
            gateFailures: []
        )
    }

    @Test("conversation page exists and replies with the candidate")
    func conversation() throws {
        #expect(EditorPage.allCases.contains(.assistant))
        #expect(EditorPage.assistant.title == "AI 对话")
        #expect(!EditorPage.assistant.icon.isEmpty)
        let model = TimelineDemoModel()
        let before = model.assistantMessages.count
        model.appendAssistantMessage(.user, "做一条测评")
        #expect(model.assistantMessages.count == before + 1)
        model.appendAssistantMessage(
            .assistant,
            "先导入素材，我来剪。"
        )
        guard let candidate = try makeGeneratedCandidate() else { return }
        model.assistantCandidate = candidate
        model.appendAssistantGenerationReply()
        let last = try #require(model.assistantMessages.last)
        #expect(last.role == .assistant)
        #expect(last.text.contains(candidate.summary))
    }

    @Test("applying a template candidate is one undoable sequence")
    func applyTemplateCandidate() throws {
        let model = TimelineDemoModel()
        let before = model.project.sequences.count
        guard let candidate = try makeTemplateCandidate() else { return }
        model.templateCandidate = candidate
        model.applyTemplateCandidate()
        #expect(model.project.sequences.count == before + 1)
        #expect(model.sequenceID == candidate.sequence.id)
        model.undo()
        #expect(model.project.sequences.count == before)
        #expect(model.sequenceID != candidate.sequence.id)
    }

    @Test("template reply reports coverage and warnings")
    func templateReply() throws {
        let model = TimelineDemoModel()
        guard let candidate = try makeTemplateCandidate() else { return }
        model.templateCandidate = candidate
        model.appendTemplateGenerationReply()
        let last = try #require(model.assistantMessages.last)
        #expect(last.text.contains("模板初剪"))
        #expect(last.text.contains(candidate.plan.title))
    }

    @Test("template candidate can be appended to the current timeline")
    func appendTemplateCandidate() throws {
        let model = TimelineDemoModel()
        guard let candidate = try makeTemplateCandidate() else { return }
        let originalSequenceID = model.sequenceID
        let beforeTracks = model.tracks.count
        let beforeDuration = try #require(model.currentSequence?.duration)
        model.templateCandidate = candidate

        #expect(model.appendTemplateCandidateToCurrentTimeline())

        #expect(model.sequenceID == originalSequenceID)
        #expect(model.tracks.count > beforeTracks)
        #expect(model.tracks.contains { $0.name.hasPrefix("AI · ") })
        let fourSeconds = try RationalTime(num: 4, den: 1)
        let expectedDuration = try beforeDuration + fourSeconds
        #expect(model.currentSequence?.duration == expectedDuration)
        let candidateClipID = candidate.sequence.tracks
            .flatMap(\.clips)
            .first?
            .id
        #expect(model.allClips.contains { $0.id == candidateClipID } == false)

        model.undo()
        #expect(model.tracks.count == beforeTracks)
    }

    private func makeTemplateCandidate() throws -> TemplateAssistantCandidate? {
        let assetID = AssetID()
        let url = URL(fileURLWithPath: "/tmp/template-generated.mov")
        guard let duration = EditTime.time(seconds: 4),
              let range = try? TimeRange(start: .zero, end: duration) else {
            return nil
        }
        let clip = try Clip(
            assetID: assetID,
            sourceRange: range,
            destRange: range
        )
        let sequence = try Sequence(
            name: "模板生成",
            tracks: [try Track(kind: .video, clips: [clip])]
        )
        let plan = TemplatePlan(
            title: "模板生成",
            template: .vlog,
            speech: [
                TemplateClip(
                    assetID: assetID,
                    sourceRange: range,
                    destRange: range,
                    kind: .video,
                    motion: .pushIn,
                    muted: true
                )
            ],
            overlays: [],
            texts: [],
            musicAssetID: nil,
            totalDuration: duration,
            warnings: []
        )
        let score = TemplateEvaluator.evaluate(plan: plan)
        return TemplateAssistantCandidate(
            plan: plan,
            sequence: sequence,
            score: score,
            assets: [assetID: url],
            durations: [assetID: duration],
            gateFailures: []
        )
    }

    @Test("applying a candidate is one undoable sequence")
    func applyCandidate() throws {
        let model = TimelineDemoModel()
        let before = model.project.sequences.count
        guard let candidate = try makeGeneratedCandidate() else { return }
        model.assistantCandidate = candidate

        model.applyAssistantCandidate()

        #expect(model.project.sequences.count == before + 1)
        #expect(model.sequenceID == candidate.sequence.id)

        model.undo()
        #expect(model.project.sequences.count == before)
        #expect(model.sequenceID != candidate.sequence.id)
    }
}

// swiftlint:enable type_body_length
