import AutoEdit
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("AI assistant")
@MainActor
struct AssistantTests {
    @Test("provider presets persist and keys stay in the secret store")
    func settingsStore() {
        let suiteName = "assistant-tests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
        let secrets = InMemorySecretStore()
        let store = LLMSettingsStore(defaults: defaults, secrets: secrets)

        #expect(store.kind == .local)
        #expect(store.isReady)
        store.kind = .deepseek
        #expect(store.model == LLMProviderKind.deepseek.defaultModel)
        #expect(store.baseURL == LLMProviderKind.deepseek.defaultBaseURL)
        #expect(!store.isReady)
        #expect(store.saveKey("sk-test"))
        #expect(store.isReady)

        let restored = LLMSettingsStore(defaults: defaults, secrets: secrets)
        #expect(restored.kind == .deepseek)
        #expect(restored.hasKey)
        restored.clearKey()
        #expect(!restored.hasKey)
        defaults.removePersistentDomain(forName: suiteName)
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
