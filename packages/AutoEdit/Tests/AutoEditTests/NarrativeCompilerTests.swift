import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Narrative compiler")
struct NarrativeCompilerTests {
    private struct Media {
        let catalog: MediaCatalog
        let talk: MediaAsset
        let broll: MediaAsset
    }

    private struct PlanFixture {
        let plan: NarrativePlan
        let catalog: MediaCatalog
        let talk: MediaAsset
        let broll: MediaAsset
    }

    private func makeMedia() throws -> Media {
        guard let talkTime = EditTime.time(seconds: 20),
              let brollTime = EditTime.time(seconds: 10) else {
            throw NarrativeError.invalidTime
        }
        let talk = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/talk.mov"),
            duration: talkTime
        )
        let broll = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/broll.mov"),
            duration: brollTime
        )
        return Media(
            catalog: try MediaCatalog(assets: [talk, broll]),
            talk: talk,
            broll: broll
        )
    }

    private func makeAnalysis(talk: MediaAsset) -> SemanticAnalysis {
        SemanticAnalysis(
            assetID: talk.id.description,
            path: talk.url.path,
            duration: 20,
            transcript: [
                SemanticTranscriptSegment(
                    start: 0,
                    end: 3,
                    text: "今天聊聊自动剪辑。",
                    words: [SemanticWord(start: 0, end: 3, text: "今天聊聊自动剪辑")]
                )
            ],
            scenes: [],
            embeddedScenes: 0,
            whisperModel: "fake",
            embedModel: nil
        )
    }

    private func makePlan() throws -> PlanFixture {
        let media = try makeMedia()
        let plan = try NarrativePlanner().plan(
            request: NarrativePlanningRequest(
                title: "compile",
                talkAssetID: media.talk.id,
                analysis: makeAnalysis(talk: media.talk),
                targetDuration: nil
            ),
            catalog: media.catalog,
            search: { [broll = media.broll] _ in
                [
                    SemanticMatch(
                        assetID: broll.id.description,
                        sceneIndex: 0,
                        start: 1,
                        end: 4,
                        score: 0.4
                    )
                ]
            }
        )
        return PlanFixture(
            plan: plan,
            catalog: media.catalog,
            talk: media.talk,
            broll: media.broll
        )
    }

    @Test("speech stays on V1 and B-roll on V2")
    func compilesTracks() throws {
        let fixture = try makePlan()
        let compiled = try NarrativeCompiler.compile(
            plan: fixture.plan,
            catalog: fixture.catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )

        #expect(compiled.sequence.tracks.count == 2)
        let overlay = try #require(
            compiled.sequence.tracks.first { $0.name.contains("B-roll") }
        )
        let speech = try #require(
            compiled.sequence.tracks.first { $0.name.contains("口播") }
        )
        #expect(overlay.clips.count == 1)
        #expect(overlay.clips[0].assetID != fixture.talk.id)
        #expect(overlay.clips[0].audioMode == .muted)
        #expect(speech.clips.count == 1)
        #expect(speech.clips[0].assetID == fixture.talk.id)
        #expect(speech.clips[0].audioMode == .embedded)
        #expect(compiled.sequence.markers.count == 1)
        #expect(compiled.project.sequences.first?.id == compiled.sequence.id)

        let score = NarrativeEvaluator.evaluate(plan: fixture.plan)
        #expect(score.technicalPass)
        #expect(score.overlayShotCount == 1)
        #expect(NarrativeGates.narrative.passes(score))
    }

    @Test("low relevance fails the P2 gate")
    func lowRelevanceFails() throws {
        let score = NarrativeScore(
            technicalPass: true,
            issues: [],
            transcriptCoverage: 1,
            visualRelevance: 0.4,
            speechSeconds: 3,
            speechShotCount: 1,
            overlayShotCount: 1
        )
        let failures = NarrativeGates.narrative.failures(for: score)
        #expect(failures.contains { $0.contains("visual relevance") })
        #expect(!NarrativeGates.narrative.passes(score))
    }

    @Test("report round-trips through JSON")
    func reportEncodes() throws {
        let fixture = try makePlan()
        let score = NarrativeEvaluator.evaluate(plan: fixture.plan)
        let report = NarrativeReport(
            title: fixture.plan.title,
            talkAssetID: fixture.talk.id,
            plan: fixture.plan,
            score: score,
            gates: .narrative,
            gateFailures: [],
            export: nil,
            outputPath: "/tmp/out.mp4",
            fileSizeBytes: 123
        )
        let data = try JSONEncoder().encode(report)
        let restored = try JSONDecoder().decode(NarrativeReport.self, from: data)
        #expect(restored.plan == fixture.plan)
        #expect(restored.score == score)
        #expect(restored.outputPath == "/tmp/out.mp4")
    }
}
