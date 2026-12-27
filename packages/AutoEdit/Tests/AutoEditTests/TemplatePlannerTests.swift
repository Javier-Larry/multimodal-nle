// swiftlint:disable file_length
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Template planner")
struct TemplatePlannerTests { // swiftlint:disable:this type_body_length
    private struct Fixture {
        let catalog: MediaCatalog
        let talk: MediaAsset
        let photo: MediaAsset
        let broll: MediaAsset
        let analysis: SemanticAnalysis
    }

    private func makeFixture() throws -> Fixture {
        guard let talkDuration = EditTime.time(seconds: 20),
              let stillDuration = EditTime.time(seconds: 30),
              let brollDuration = EditTime.time(seconds: 10) else {
            throw NarrativeError.invalidTime
        }
        let talk = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/talk.mov"),
            duration: talkDuration
        )
        let photo = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/photo.jpg"),
            duration: stillDuration,
            kind: .image,
            pixelSize: CGSize(width: 1080, height: 1920)
        )
        let broll = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/broll.mov"),
            duration: brollDuration
        )
        return Fixture(
            catalog: try MediaCatalog(assets: [talk, photo, broll]),
            talk: talk,
            photo: photo,
            broll: broll,
            analysis: makeAnalysis(talk: talk)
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
                    text: "先看这块蓝色。",
                    words: [
                        SemanticWord(start: 0, end: 2.9, text: "先看这块蓝色。")
                    ]
                ),
                SemanticTranscriptSegment(
                    start: 4,
                    end: 7,
                    text: "再听一下快门声音。",
                    words: [
                        SemanticWord(start: 4, end: 6.9, text: "再听一下快门声音。")
                    ]
                )
            ],
            scenes: [],
            embeddedScenes: 0,
            whisperModel: "fake",
            embedModel: nil
        )
    }

    private func search(_ query: String, fixture: Fixture) -> [SemanticMatch] {
        let asset = query.contains("快门") ? fixture.broll : fixture.photo
        return [
            SemanticMatch(
                assetID: asset.id.description,
                sceneIndex: 0,
                start: 0,
                end: 5,
                score: 0.5
            )
        ]
    }

    @Test("review template adds intro, name card, overlays and outro")
    func reviewPlan() throws {
        let fixture = try makeFixture()
        guard let target = EditTime.time(seconds: 12) else { return }
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "相机测评",
                template: .review,
                hostName: "小林",
                targetDuration: target
            ),
            analysis: fixture.analysis,
            catalog: fixture.catalog,
            beats: nil,
            search: { self.search($0, fixture: fixture) }
        )

        #expect(plan.template == .review)
        #expect(!plan.speech.isEmpty)
        #expect(plan.overlays.count >= 3)
        #expect(plan.texts.contains { $0.role == .title })
        #expect(plan.texts.contains { $0.role == .nameCard })
        #expect(plan.texts.contains { $0.role == .outro })
        #expect(plan.texts.first { $0.role == .nameCard }?.content == "小林")
        #expect(plan.overlays.contains {
            abs(
                EditTime.seconds($0.destRange.end)
                    - EditTime.seconds(plan.totalDuration)
            ) < 0.01
        })
        let photoOverlay = try #require(
            plan.overlays.first { $0.assetID == fixture.photo.id }
        )
        #expect(photoOverlay.kind == .image)
        #expect(photoOverlay.baseScale > 3)
        #expect(photoOverlay.motion == .kenBurns)
        #expect(EditTime.seconds(plan.totalDuration) <= 12.2)
        #expect(EditTime.seconds(plan.totalDuration) > 8)

        let score = TemplateEvaluator.evaluate(plan: plan)
        #expect(score.hasIntro)
        #expect(score.hasOutro)
        #expect(score.transcriptCoverage == 1)
        #expect(TemplateGates.standard.passes(score))
    }

    @Test("review compiles into text, B-roll and speech tracks")
    func reviewCompile() throws {
        let fixture = try makeFixture()
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "相机测评",
                template: .review,
                hostName: "小林"
            ),
            analysis: fixture.analysis,
            catalog: fixture.catalog,
            beats: nil,
            search: { self.search($0, fixture: fixture) }
        )
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: fixture.catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(compiled.sequence.tracks.count >= 3)
        let text = try #require(
            compiled.sequence.tracks.first { $0.name.contains("文字 · title") }
        )
        let overlay = try #require(
            compiled.sequence.tracks.first { $0.name.contains("B-roll") }
        )
        let speech = try #require(
            compiled.sequence.tracks.first { $0.name.contains("口播") }
        )
        #expect(text.clips.allSatisfy { $0.sourceKind == .text })
        #expect(text.clips.allSatisfy { $0.animation != nil })
        #expect(overlay.clips.contains { $0.sourceKind == .image })
        #expect(overlay.clips.contains { $0.animation != nil })
        #expect(speech.clips.allSatisfy { $0.sourceKind == .video })
        #expect(speech.clips.allSatisfy { $0.audioMode == .embedded })
        #expect(compiled.sequence.markers.count == plan.texts.count)
    }

    @Test("tutorial adds step titles and interview keeps a name card")
    func variants() throws {
        let fixture = try makeFixture()
        let tutorial = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "相机教程",
                template: .tutorial,
                hostName: "小林"
            ),
            analysis: fixture.analysis,
            catalog: fixture.catalog,
            beats: nil,
            search: { self.search($0, fixture: fixture) }
        )
        #expect(tutorial.template == .tutorial)
        #expect(tutorial.texts.contains { $0.role == .chapter })
        #expect(tutorial.texts.contains { $0.role == .title })

        let interview = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "摄影师访谈",
                template: .interview,
                hostName: "小林"
            ),
            analysis: fixture.analysis,
            catalog: fixture.catalog,
            beats: nil,
            search: { self.search($0, fixture: fixture) }
        )
        #expect(interview.template == .interview)
        let cards = interview.texts.filter { $0.role == .nameCard }
        #expect(cards.count == 1)
        #expect(cards.first?.content == "小林")
        let compiled = try TemplateCompiler.compile(
            plan: interview,
            catalog: fixture.catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(compiled.sequence.tracks.contains { $0.name.contains("nameCard") })
    }

    @Test("typewriter title compiles into per-character tracks")
    func typewriterTitle() throws {
        let fixture = try makeFixture()
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "逐字标题",
                template: .review,
                hostName: "",
                typewriterTitle: true
            ),
            analysis: fixture.analysis,
            catalog: fixture.catalog,
            beats: nil,
            search: { self.search($0, fixture: fixture) }
        )
        #expect(plan.texts.contains { $0.entrance == .typewriter })
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: fixture.catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        let charTracks = compiled.sequence.tracks.filter {
            $0.name.contains("typewriter")
        }
        #expect(charTracks.count == 4)
        #expect(charTracks.allSatisfy { $0.clips.count == 1 })
        #expect(charTracks.allSatisfy { $0.clips[0].sourceKind == .text })
    }

    @Test("vlog template cuts on beats and adds music")
    func vlogPlan() throws {
        let fixture = try makeFixture()
        guard let target = EditTime.time(seconds: 10),
              let musicDuration = EditTime.time(seconds: 30) else { return }
        let music = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/music.m4a"),
            duration: musicDuration
        )
        let catalog = try MediaCatalog(
            assets: fixture.catalog.assets + [music]
        )
        let beats = try AutoEditFixtures.beats(bpm: 128, seconds: 20)
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "旅行 Vlog",
                template: .vlog,
                targetDuration: target,
                musicAssetID: music.id
            ),
            analysis: nil,
            catalog: catalog,
            beats: beats,
            search: { _ in [] }
        )

        #expect(plan.template == .vlog)
        #expect(plan.speech.count > 3)
        #expect(plan.musicAssetID == music.id)
        #expect(plan.texts.contains { $0.role == .title })
        #expect(plan.texts.contains { $0.role == .outro })
        #expect(abs(EditTime.seconds(plan.totalDuration) - 10) < 0.1)
        #expect(plan.speech.contains { $0.motion == .kenBurns })
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(compiled.sequence.tracks.contains { $0.kind == .audio })
        #expect(!compiled.sequence.tracks.contains { $0.name.contains("B-roll") })
        #expect(TemplateGates.standard.passes(TemplateEvaluator.evaluate(plan: plan)))
    }

    @Test("subtitles split long sentences and follow dest time")
    func subtitleBuilder() throws {
        let pieces = SubtitleBuilder.chunks(
            "这是特别长的一句口播，需要被切成几行才放得下。",
            maxCharacters: 10
        )
        #expect(pieces.count > 1)
        #expect(pieces.allSatisfy { $0.count <= 10 })
        guard let total = EditTime.time(seconds: 6),
              let destination = try? TimeRange(start: .zero, end: total) else {
            return
        }
        let clips = SubtitleBuilder.clips(
            cuts: [SpeechSegment(start: 0, end: 6, text: "这是特别长的一句口播，需要被切开。")],
            destinations: [destination],
            maxCharacters: 8
        )
        #expect(clips.count > 1)
        #expect(clips.allSatisfy { $0.role == .subtitle })
        #expect(clips.first?.destRange.start == .zero)
        #expect(clips.last?.destRange.end == total)
        for pair in zip(clips, clips.dropFirst()) {
            #expect(pair.0.destRange.end <= pair.1.destRange.start)
        }
    }

    @Test("review plans subtitles and ducks music under narration")
    func subtitlesPlan() throws {
        let fixture = try makeFixture()
        guard let musicDuration = EditTime.time(seconds: 30) else { return }
        let music = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/music.m4a"),
            duration: musicDuration
        )
        let catalog = try MediaCatalog(assets: fixture.catalog.assets + [music])
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "字幕测评",
                template: .review,
                hostName: "",
                musicAssetID: music.id,
                subtitles: true,
                duckMusic: true
            ),
            analysis: fixture.analysis,
            catalog: catalog,
            beats: nil,
            search: { self.search($0, fixture: fixture) }
        )
        #expect(!plan.subtitles.isEmpty)
        #expect(plan.duckMusic)
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(compiled.sequence.tracks.contains { $0.name.contains("subtitle") })
        let musicClip = try #require(
            compiled.sequence.tracks
                .first { $0.kind == .audio }?
                .clips.first
        )
        let keyframes = musicClip.audio.volumeKeyframes
        #expect(keyframes.count > 2)
        #expect(zip(keyframes, keyframes.dropFirst()).allSatisfy { $0.time < $1.time })
        #expect(keyframes.contains { $0.gain < 0.5 })
    }

    @Test("promo template is visual-only with title, tagline and outro")
    func promoPlan() throws {
        let fixture = try makeFixture()
        guard let target = EditTime.time(seconds: 8),
              let musicDuration = EditTime.time(seconds: 30) else { return }
        let music = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/music.m4a"),
            duration: musicDuration
        )
        let catalog = try MediaCatalog(
            assets: [fixture.photo, fixture.broll, music]
        )
        let beats = try AutoEditFixtures.beats(bpm: 120, seconds: 20)
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "新品上架",
                template: .promo,
                targetDuration: target,
                musicAssetID: music.id,
                tagline: "轻一点，更快一点"
            ),
            analysis: nil,
            catalog: catalog,
            beats: beats,
            search: { _ in [] }
        )
        #expect(plan.template == .promo)
        #expect(!plan.speech.isEmpty)
        #expect(plan.texts.contains { $0.role == .title })
        #expect(plan.texts.contains { $0.content == "轻一点，更快一点" })
        #expect(plan.texts.contains { $0.role == .outro })
        #expect(abs(EditTime.seconds(plan.totalDuration) - 8) < 0.1)
        #expect(!plan.duckMusic)
        let score = TemplateEvaluator.evaluate(plan: plan)
        #expect(score.transcriptCoverage == 1)
        #expect(TemplateGates.standard.passes(score))
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(compiled.sequence.tracks.contains { $0.name == "V1 · 画面" })
        #expect(!compiled.sequence.tracks.contains { $0.name.contains("口播") })
    }

    @Test("vlog template derives duration from the visual material when no target is set")
    func vlogAutoDuration() throws {
        guard let photoDuration = EditTime.time(seconds: 3) else { return }
        let first = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/a.jpg"),
            duration: photoDuration,
            kind: .image,
            pixelSize: CGSize(width: 1920, height: 1080)
        )
        let second = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/b.jpg"),
            duration: photoDuration,
            kind: .image,
            pixelSize: CGSize(width: 1920, height: 1080)
        )
        let catalog = try MediaCatalog(assets: [first, second])
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(title: "照片 Vlog", template: .vlog),
            analysis: nil,
            catalog: catalog,
            beats: nil,
            search: { _ in [] }
        )

        // 1.6s intro + 2.0s outro + the two 3s stills, with no 15s default.
        #expect(abs(EditTime.seconds(plan.totalDuration) - 9.6) < 0.1)
        #expect(plan.speech.last?.destRange.end == plan.totalDuration)
    }

    @Test("promo template derives duration from the visual material when no target is set")
    func promoAutoDuration() throws {
        guard let photoDuration = EditTime.time(seconds: 3) else { return }
        let first = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/a.jpg"),
            duration: photoDuration,
            kind: .image,
            pixelSize: CGSize(width: 1920, height: 1080)
        )
        let second = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/b.jpg"),
            duration: photoDuration,
            kind: .image,
            pixelSize: CGSize(width: 1920, height: 1080)
        )
        let catalog = try MediaCatalog(assets: [first, second])
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: "新品上架",
                template: .promo,
                tagline: "轻一点，更快一点"
            ),
            analysis: nil,
            catalog: catalog,
            beats: nil,
            search: { _ in [] }
        )

        // 1.4s intro + 1.8s outro + the two 3s stills.
        #expect(abs(EditTime.seconds(plan.totalDuration) - 9.2) < 0.1)
        #expect(plan.speech.last?.destRange.end == plan.totalDuration)
    }
}
