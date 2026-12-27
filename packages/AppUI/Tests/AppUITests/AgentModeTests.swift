import AutoEdit
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("Agent edit mode")
@MainActor
struct AgentModeTests {
    private func makeEditedOutcome(
        changing model: TimelineDemoModel
    ) throws -> EditAgentOutcome {
        let original = try #require(model.currentSequence)
        let video = try #require(original.tracks.first { $0.kind == .video })
        let audio = try #require(original.tracks.first { $0.kind == .audio })
        let trimmedClips = Array(video.clips.dropLast())
        let editedVideo = try Track(
            id: video.id,
            kind: .video,
            name: video.name,
            clips: trimmedClips
        )
        let edited = try Sequence(
            id: original.id,
            name: original.name,
            tracks: [editedVideo, audio]
        )
        let sibling = try Sequence(name: "未受影响的序列")
        let project = try Project(
            schemaVersion: model.project.schemaVersion,
            frameRate: model.project.frameRate,
            sequences: [edited, sibling]
        )
        return EditAgentOutcome(
            project: project,
            timelineVersion: 1,
            sequenceID: edited.id,
            summary: "去掉最后一镜",
            steps: [],
            usage: AgentUsage(
                promptTokens: 100,
                completionTokens: 20,
                totalTokens: 120
            ),
            findings: [],
            score: nil,
            messages: [],
            didReachLimit: false
        )
    }

    @Test("applying a candidate swaps only the current sequence in one undoable step")
    func applyCandidate() throws {
        let model = TimelineDemoModel()
        let originalClips = model.videoClips
        let outcome = try makeEditedOutcome(changing: model)
        let candidate = AgentEditCandidate(outcome: outcome)

        model.agentCandidates = [candidate]
        model.applyAgentCandidate(candidate)

        #expect(model.videoClips.count == originalClips.count - 1)
        #expect(model.agentCandidates.isEmpty)
        #expect(model.statusIsError == false)
        #expect(model.canUndo)
        // Other sequences the model saw are not copied in: the editor only
        // swaps the sequence the user was looking at.
        #expect(model.project.sequences.count == 1)

        model.undo()
        #expect(model.videoClips == originalClips)
    }

    @Test("discarding candidates leaves the project untouched")
    func discardCandidates() throws {
        let model = TimelineDemoModel()
        let originalClips = model.videoClips
        let outcome = try makeEditedOutcome(changing: model)
        model.agentCandidates = [AgentEditCandidate(outcome: outcome)]
        model.agentStreamingText = "正在思考"
        model.agentError = "旧错误"

        model.discardAgentCandidates()

        #expect(model.agentCandidates.isEmpty)
        #expect(model.agentStreamingText.isEmpty)
        #expect(model.agentError == nil)
        #expect(model.videoClips == originalClips)
        #expect(!model.canUndo)
    }

    @Test("local provider is rejected before starting the sidecar")
    func localProviderRejected() async {
        let model = TimelineDemoModel()
        await model.runAgentInstruction(
            "删掉最后一个镜头",
            candidateCount: 1,
            provider: LLMProviderSettings(kind: .local),
            apiKey: nil
        )

        #expect(model.agentCandidates.isEmpty)
        #expect(model.agentError?.contains("DeepSeek") == true)
    }

    @Test("cloud provider without a key is rejected before starting the sidecar")
    func missingKeyRejected() async {
        let model = TimelineDemoModel()
        await model.runAgentInstruction(
            "删掉最后一个镜头",
            candidateCount: 1,
            provider: LLMProviderSettings(kind: .deepseek),
            apiKey: "   "
        )

        #expect(model.agentCandidates.isEmpty)
        #expect(model.agentError?.contains("API key") == true)
    }

    @Test("cloud calls are rejected until the user explicitly enables them")
    func cloudDisabledRejected() async {
        let model = TimelineDemoModel()
        await model.runAgentInstruction(
            "删掉最后一个镜头",
            candidateCount: 1,
            provider: LLMProviderSettings(kind: .deepseek),
            apiKey: "sk-test",
            allowCloud: false
        )

        #expect(model.agentCandidates.isEmpty)
        #expect(model.agentError?.contains("DeepSeek") == true)
    }

    @Test("candidate summary exposes shape, duration, and token count")
    func candidateSummary() throws {
        let model = TimelineDemoModel()
        let outcome = try makeEditedOutcome(changing: model)
        let candidate = AgentEditCandidate(outcome: outcome)

        #expect(candidate.summary.contains("tokens"))
        #expect(candidate.rankText.count == 5)
        #expect(candidate.didReachLimit == false)
        #expect(candidate.findings.isEmpty)
    }

    @Test("a read-only plan can be shown and discarded without touching the project")
    func planState() throws {
        let model = TimelineDemoModel()
        let originalClips = model.videoClips
        let outcome = try makeEditedOutcome(changing: model)
        let plan = AgentEditPlan(
            instruction: "去掉最后一镜",
            outcome: outcome
        )
        model.agentPlan = plan

        #expect(plan.text == "去掉最后一镜")
        #expect(plan.instruction == "去掉最后一镜")
        #expect(model.videoClips == originalClips)
        #expect(!model.canUndo)

        model.discardAgentPlan()
        #expect(model.agentPlan == nil)
        #expect(model.videoClips == originalClips)
    }

    @Test("only cut without a selected clip is rejected before starting the sidecar")
    func onlyCutMissingTargetRejected() async {
        let model = TimelineDemoModel()
        await model.runAgentInstruction(
            "把饱和度调低",
            candidateCount: 2,
            provider: LLMProviderSettings(kind: .deepseek),
            apiKey: "sk-test",
            mode: .onlyCut,
            onlyCutClipID: nil
        )

        #expect(model.agentCandidates.isEmpty)
        #expect(model.agentError?.contains("Only Cut") == true)
    }

    @Test("only cut rejects a clip that is not on the current sequence")
    func onlyCutStaleTargetRejected() async {
        let model = TimelineDemoModel()
        await model.runAgentInstruction(
            "把饱和度调低",
            candidateCount: 1,
            provider: LLMProviderSettings(kind: .deepseek),
            apiKey: "sk-test",
            mode: .onlyCut,
            onlyCutClipID: ClipID()
        )

        #expect(model.agentCandidates.isEmpty)
        #expect(model.agentError?.contains("Only Cut") == true)
    }

    @Test("only cut chooser lists every clip on the current sequence with real times")
    func onlyCutChoices() throws {
        let model = TimelineDemoModel()
        let sequence = try #require(model.currentSequence)
        let clips = sequence.tracks.flatMap(\.clips)
        let choices = model.onlyCutClipChoices

        #expect(!clips.isEmpty)
        #expect(choices.count == clips.count)
        #expect(Set(choices.map(\.id)) == Set(clips.map(\.id)))
        #expect(choices.allSatisfy { $0.endSeconds > $0.startSeconds })
        #expect(choices.contains { $0.id == model.videoClips.first?.id })
        #expect(model.onlyCutChoice(for: clips.first?.id)?.id == clips.first?.id)
        #expect(model.onlyCutChoice(for: ClipID()) == nil)
    }
}
