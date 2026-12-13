import EditTools
import Foundation
import RenderPipeline
import Testing
import TimelineCore
@testable import AutoEdit

private final class StubCritiqueService: DraftCritiqueService {
    func critique(
        rubric: String,
        frames: [(path: String, label: String?)]
    ) throws -> AgentCritique {
        #expect(!rubric.isEmpty)
        #expect(frames.isEmpty)
        return AgentCritique(
            verdict: .revise,
            score: 61,
            issues: ["opening frame is flat"],
            suggestions: ["open on the action"],
            usage: AgentUsage(promptTokens: 30, completionTokens: 10, totalTokens: 40),
            provider: "stub",
            model: "stub"
        )
    }
}

@Suite("Draft review")
struct DraftReviewTests {
    @Test("samples the opening and each shot midpoint")
    func frameTimes() throws {
        let fixture = try makeAgentProject()
        let sequence = try #require(fixture.project.sequences.first)
        let times = DraftReviewPipeline.frameTimes(
            sequence: sequence,
            maximumFrames: 4
        )
        #expect(times.count == 3)
        #expect(times[0] == (try agentTime(0)))
        #expect(times[1] == (try agentTime(2)))
        #expect(times[2] == (try agentTime(6)))
        #expect(
            DraftReviewPipeline.frameTimes(sequence: sequence, maximumFrames: 0).isEmpty
        )
    }

    @Test("deterministic review reports errors without a model call")
    func deterministicOnly() async throws {
        let fixture = try makeAgentTextFixture()
        let sequence = try #require(fixture.project.sequences.first)
        let report = try await DraftReviewPipeline.review(
            DraftReviewRequest(
                project: fixture.project,
                sequenceID: fixture.sequenceID,
                assets: [:],
                settings: try RenderSettings(
                    width: 640,
                    height: 360,
                    frameRate: try agentTime(30)
                ),
                frameRate: try agentTime(30),
                aspectRatio: 16.0 / 9.0,
                maximumFrames: 0,
                directory: URL(fileURLWithPath: "/tmp/draft-review-test")
            )
        )
        #expect(report.findings.contains { $0.code == .textReadingSpeed })
        #expect(report.frames.isEmpty)
        #expect(report.critique == nil)
        #expect(report.needsRevision)
        #expect(report.summary.contains("结构问题"))
        #expect(report.promptText().contains("text_reading_speed"))
        #expect(sequence.tracks[0].clips.count == 2)
    }

    @Test("vision verdicts merge with findings into one review")
    func critiqueMerge() throws {
        let report = DraftReviewReport(
            findings: [
                EditFinding(
                    severity: .warning,
                    code: .jumpCut,
                    message: "jump cut",
                    timeSeconds: 2
                )
            ],
            score: try StructuralEvaluator.evaluate(
                sequence: try #require(makeAgentProject().project.sequences.first),
                context: EditScoreContext(
                    style: .vlog,
                    pacing: .moderate,
                    frameRate: try agentTime(30),
                    beats: nil
                )
            ),
            frames: [],
            critique: try StubCritiqueService().critique(rubric: "r", frames: [])
        )
        #expect(report.needsRevision)
        #expect(report.summary.contains("视觉评分 61"))
        let text = report.promptText()
        #expect(text.contains("jump_cut"))
        #expect(text.contains("opening frame is flat"))
        #expect(text.contains("open on the action"))
    }

    @Test("a warning alone does not block approval")
    func warningsDoNotBlock() throws {
        let score = try StructuralEvaluator.evaluate(
            sequence: try #require(makeAgentProject().project.sequences.first),
            context: EditScoreContext(
                style: .vlog,
                pacing: .moderate,
                frameRate: try agentTime(30),
                beats: nil
            )
        )
        let report = DraftReviewReport(
            findings: [
                EditFinding(
                    severity: .warning,
                    code: .lateHook,
                    message: "late hook",
                    timeSeconds: 4
                )
            ],
            score: score,
            frames: [],
            critique: nil
        )
        #expect(!report.needsRevision)
    }
}
