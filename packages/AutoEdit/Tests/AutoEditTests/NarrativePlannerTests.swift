import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Narrative planner")
struct NarrativePlannerTests {
    private struct MediaFixture {
        let catalog: MediaCatalog
        let talk: MediaAsset
        let broll: [MediaAsset]
    }

    private struct PlannerFixture {
        let catalog: MediaCatalog
        let talk: MediaAsset
        let broll: [MediaAsset]
        let analysis: SemanticAnalysis
    }

    private func makeMedia() throws -> MediaFixture {
        guard let talkDuration = EditTime.time(seconds: 20),
              let brollDuration = EditTime.time(seconds: 10) else {
            throw NarrativeError.invalidTime
        }
        let talk = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/talk.mov"),
            duration: talkDuration,
            displayName: "talk.mov"
        )
        let broll = [
            MediaAsset(
                url: URL(fileURLWithPath: "/tmp/broll-0.mov"),
                duration: brollDuration,
                displayName: "broll-0.mov"
            ),
            MediaAsset(
                url: URL(fileURLWithPath: "/tmp/broll-1.mov"),
                duration: brollDuration,
                displayName: "broll-1.mov"
            )
        ]
        return MediaFixture(
            catalog: try MediaCatalog(assets: [talk] + broll),
            talk: talk,
            broll: broll
        )
    }

    private func makeAnalysis(talk: MediaAsset) -> SemanticAnalysis {
        let transcript = [
            SemanticTranscriptSegment(
                start: 0,
                end: 3.2,
                text: "嗯，大家好，今天聊聊自动剪辑。",
                words: [
                    SemanticWord(start: 0.0, end: 0.4, text: "嗯"),
                    SemanticWord(start: 0.4, end: 3.0, text: "大家好今天聊聊自动剪辑")
                ]
            ),
            SemanticTranscriptSegment(
                start: 4.0,
                end: 4.3,
                text: "嗯",
                words: [SemanticWord(start: 4.0, end: 4.3, text: "嗯")]
            ),
            SemanticTranscriptSegment(
                start: 5.0,
                end: 8.6,
                text: "我们先看音乐的部分。",
                words: [
                    SemanticWord(start: 5.0, end: 8.5, text: "我们先看音乐的部分")
                ]
            )
        ]
        return SemanticAnalysis(
            assetID: talk.id.description,
            path: talk.url.path,
            duration: 20,
            transcript: transcript,
            scenes: [],
            embeddedScenes: 0,
            whisperModel: "fake",
            embedModel: nil
        )
    }

    private func makeFixture() throws -> PlannerFixture {
        let media = try makeMedia()
        return PlannerFixture(
            catalog: media.catalog,
            talk: media.talk,
            broll: media.broll,
            analysis: makeAnalysis(talk: media.talk)
        )
    }

    private func match(
        _ asset: MediaAsset,
        scene: Int,
        start: Double,
        end: Double,
        score: Double
    ) -> SemanticMatch {
        SemanticMatch(
            assetID: asset.id.description,
            sceneIndex: scene,
            start: start,
            end: end,
            score: score
        )
    }

    @Test("drops fillers and pauses, then places B-roll")
    func plansSpeechAndOverlays() throws {
        let fixture = try makeFixture()
        var queries: [String] = []
        let plan = try NarrativePlanner().plan(
            request: NarrativePlanningRequest(
                title: "demo",
                talkAssetID: fixture.talk.id,
                analysis: fixture.analysis,
                targetDuration: nil
            ),
            catalog: fixture.catalog,
            search: { query in
                queries.append(query)
                return [
                    self.match(fixture.broll[0], scene: 0, start: 1, end: 4, score: 0.3),
                    self.match(fixture.broll[1], scene: 1, start: 0, end: 3, score: 0.2)
                ]
            }
        )

        #expect(plan.speech.count == 2)
        #expect(plan.overlays.count == 2)
        #expect(plan.transcriptCoverage == 1.0)
        #expect(abs(plan.meanCosine - 0.25) < 1e-9)
        #expect(queries.count == 2)
        #expect(queries[0].contains("自动剪辑"))

        let total = EditTime.seconds(plan.totalDuration)
        #expect(abs(total - 6.71) < 0.01)

        for (speech, overlay) in zip(plan.speech, plan.overlays) {
            #expect(overlay.assetID != fixture.talk.id)
            #expect(overlay.destRange.start >= speech.destRange.start)
            #expect(overlay.destRange.end <= speech.destRange.end)
            #expect(overlay.destRange.duration <= speech.destRange.duration)
        }
        #expect(plan.overlays[0].assetID == fixture.broll[0].id)
        #expect(plan.overlays[1].assetID == fixture.broll[1].id)
    }

    @Test("target duration trims the last speech cut")
    func trimsToTarget() throws {
        let fixture = try makeFixture()
        guard let target = EditTime.time(seconds: 4) else {
            return
        }
        let plan = try NarrativePlanner().plan(
            request: NarrativePlanningRequest(
                title: "short",
                talkAssetID: fixture.talk.id,
                analysis: fixture.analysis,
                targetDuration: target
            ),
            catalog: fixture.catalog,
            search: { _ in [] }
        )

        #expect(abs(EditTime.seconds(plan.totalDuration) - 4) < 0.01)
        #expect(plan.speech.count == 2)
        #expect(plan.overlays.isEmpty)
        #expect(plan.transcriptCoverage == 0)
    }

    @Test("one long whisper segment splits into phrases")
    func splitsLongSegment() throws {
        let fixture = try makeFixture()
        let long = SemanticAnalysis(
            assetID: fixture.talk.id.description,
            path: fixture.talk.url.path,
            duration: 20,
            transcript: [
                SemanticTranscriptSegment(
                    start: 0,
                    end: 8,
                    text: "大家好，今天聊聊颜色。蓝色让人冷静。橙色非常有活力。",
                    words: [
                        SemanticWord(start: 0.0, end: 0.5, text: "大家好，"),
                        SemanticWord(start: 0.5, end: 1.6, text: "今天聊聊颜色。"),
                        SemanticWord(start: 1.6, end: 2.7, text: "蓝色让人冷静。"),
                        SemanticWord(start: 4.0, end: 5.2, text: "橙色非常有活力。")
                    ]
                )
            ],
            scenes: [],
            embeddedScenes: 0,
            whisperModel: "fake",
            embedModel: nil
        )
        let plan = try NarrativePlanner().plan(
            request: NarrativePlanningRequest(
                title: "phrases",
                talkAssetID: fixture.talk.id,
                analysis: long,
                targetDuration: nil
            ),
            catalog: fixture.catalog,
            search: { _ in [] }
        )

        #expect(plan.speech.count == 3)
        #expect(plan.speech[0].label.contains("大家好"))
        #expect(plan.speech[0].label.contains("今天"))
        #expect(plan.speech[1].label.contains("蓝色"))
        #expect(plan.speech[2].label.contains("橙色"))
        #expect(plan.overlays.isEmpty)
    }

    @Test("a filler-only transcript has no speech")
    func rejectsEmptySpeech() throws {
        let fixture = try makeFixture()
        let empty = SemanticAnalysis(
            assetID: fixture.talk.id.description,
            path: fixture.talk.url.path,
            duration: 20,
            transcript: [
                SemanticTranscriptSegment(
                    start: 0,
                    end: 1,
                    text: "嗯",
                    words: [SemanticWord(start: 0, end: 1, text: "嗯")]
                )
            ],
            scenes: [],
            embeddedScenes: 0,
            whisperModel: "fake",
            embedModel: nil
        )

        #expect(throws: NarrativeError.noSpeech) {
            _ = try NarrativePlanner().plan(
                request: NarrativePlanningRequest(
                    title: "empty",
                    talkAssetID: fixture.talk.id,
                    analysis: empty,
                    targetDuration: nil
                ),
                catalog: fixture.catalog,
                search: { _ in [] }
            )
        }
    }
}
