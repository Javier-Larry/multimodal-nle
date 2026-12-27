// swiftlint:disable file_length
import CoreGraphics
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Theme captions and local reel")
// swiftlint:disable:next type_body_length
struct ThemeReelTests {
    private func time(_ seconds: Double) -> RationalTime {
        guard let value = EditTime.time(seconds: seconds, denominator: 1000) else {
            fatalError("invalid test time")
        }
        return value
    }

    private func captionRequest(
        mode: ThemeCaptionMode = .auto,
        prompt: String = "用这些素材做一条雨夜城市短片，加字幕"
    ) -> ThemeCaptionRequest {
        ThemeCaptionRequest(
            prompt: prompt,
            title: "雨夜城市",
            reference: "影视飓风",
            style: .cinematic,
            pacing: .moderate,
            mode: mode,
            shots: [
                ThemeCaptionShot(index: 0, duration: time(4), label: "rain.mov"),
                ThemeCaptionShot(index: 1, duration: time(4), label: "street.mov")
            ]
        )
    }

    @Test("caption JSON is validated against the shot list")
    func captionParse() throws {
        let request = captionRequest()
        let result = try ThemeCaptionPlanner.parse(
            """
            Here you go:
            ```json
            {"captions":[{"shot":1,"text":"灯火醒着"},{"shot":0,"text":"雨落下来"}]}
            ```
            """,
            request: request
        )
        #expect(result.captions.map(\.shotIndex) == [0, 1])
        #expect(result.captions.map(\.text) == ["雨落下来", "灯火醒着"])
    }

    @Test("invalid and duplicate captions are rejected")
    func captionRejections() {
        #expect(throws: ThemeCaptionError.invalidShot(9)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":9,"text":"雨夜"}]}"#,
                request: captionRequest()
            )
        }
        #expect(throws: ThemeCaptionError.duplicateShot(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"雨夜"},{"shot":0,"text":"灯火"}]}"#,
                request: captionRequest()
            )
        }
        #expect(throws: ThemeCaptionError.emptyCaption(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"   "}]}"#,
                request: captionRequest()
            )
        }
    }

    @Test("long captions are accepted and split inside their shot")
    func longCaptionSplits() throws {
        let fixture = try catalog()
        let long = String(repeating: "风", count: 40)
        let parsed = try ThemeCaptionPlanner.parse(
            #"{"captions":[{"shot":0,"text":"\#(long)"}]}"#,
            request: captionRequest()
        )
        #expect(parsed.captions.first?.text == long)
        let plan = try editPlan(
            video: fixture.video,
            photo: fixture.photo,
            music: fixture.music
        )
        let result = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: "长字幕",
                style: .cinematic,
                pacing: .moderate,
                editPlan: plan,
                captions: parsed.captions,
                musicAssetID: fixture.music
            ),
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        #expect(result.captionsEnabled)
        #expect(result.plan.subtitles.count > 1)
        #expect(
            result.plan.subtitles.allSatisfy {
                $0.destRange.start >= .zero && $0.destRange.end <= time(3)
            }
        )
    }

    @Test("auto captions skip a pure scenery prompt but captions-on never skips")
    func captionMode() {
        let scenery = captionRequest(
            mode: .auto,
            prompt: "用这些素材剪一条纯风光氛围片，不要字幕"
        )
        #expect(ThemeCaptionPlanner.shouldSkip(scenery))
        #expect(!ThemeCaptionPlanner.requiresCaptions(scenery))

        let forced = captionRequest(
            mode: .always,
            prompt: "用这些素材剪一条纯风光氛围片，不要字幕"
        )
        #expect(!ThemeCaptionPlanner.shouldSkip(forced))
        #expect(ThemeCaptionPlanner.requiresCaptions(forced))

        let asked = captionRequest(prompt: "用这些素材剪一条雨夜城市短片，自己加字幕")
        #expect(!ThemeCaptionPlanner.shouldSkip(asked))
        #expect(ThemeCaptionPlanner.requiresCaptions(asked))
    }

    private struct CatalogFixture {
        let catalog: MediaCatalog
        let video: AssetID
        let photo: AssetID
        let music: AssetID
    }

    private func catalog() throws -> CatalogFixture {
        let video = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/theme-rain.mov"),
            duration: time(10)
        )
        let photo = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/theme-street.jpg"),
            duration: time(3),
            kind: .image,
            pixelSize: CGSize(width: 1920, height: 1080)
        )
        let music = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/theme-music.mp3"),
            duration: time(30),
            kind: .audio
        )
        return CatalogFixture(
            catalog: try MediaCatalog(assets: [video, photo, music]),
            video: video.id,
            photo: photo.id,
            music: music.id
        )
    }

    private func editPlan(
        video: AssetID,
        photo: AssetID,
        music: AssetID
    ) throws -> EditPlan {
        try EditPlan(
            name: "雨夜城市",
            targetDuration: time(8),
            shots: [
                EditPlanShot(assetID: video, sourceIn: .zero, duration: time(3)),
                EditPlanShot(assetID: video, sourceIn: time(3), duration: time(3)),
                EditPlanShot(assetID: photo, sourceIn: .zero, duration: time(2))
            ],
            music: EditPlanMusic(assetID: music, duration: time(8), gain: 0.9),
            seed: 1
        )
    }

    @Test("composer creates picture, music and optional subtitle tracks")
    func composerWithCaptions() throws {
        let fixture = try catalog()
        let catalog = fixture.catalog
        let video = fixture.video
        let photo = fixture.photo
        let music = fixture.music
        let request = ThemeReelRequest(
            title: "雨夜城市",
            style: .cinematic,
            pacing: .moderate,
            editPlan: try editPlan(video: video, photo: photo, music: music),
            captions: [
                ThemeCaptionLine(shotIndex: 0, text: "雨落下来"),
                ThemeCaptionLine(shotIndex: 2, text: "灯火醒着")
            ],
            musicAssetID: music
        )
        let result = try ThemeReelComposer.compose(
            request,
            catalog: catalog,
            frameRate: time(30)
        )
        #expect(result.plan.speech.count == 3)
        #expect(result.plan.speech[0].motion == .pushIn)
        #expect(result.plan.speech[1].kind == .video)
        #expect(result.plan.speech[1].motion == .panLeft)
        #expect(result.plan.speech[2].kind == .image)
        #expect(result.plan.speech[2].motion == .kenBurns)
        #expect(result.plan.subtitles.count == 2)
        #expect(result.plan.subtitles[0].role == .subtitle)
        #expect(result.plan.texts.contains { $0.role == .title && $0.content == "雨夜城市" })
        #expect(result.captionsEnabled)
        #expect(result.captionCount == 2)
        #expect(result.gateFailures.isEmpty)

        let compiled = try TemplateCompiler.compile(
            plan: result.plan,
            catalog: catalog,
            frameRate: time(30)
        )
        #expect(compiled.sequence.duration == time(8))
        #expect(compiled.sequence.tracks.contains { $0.name == "A1 · 音乐" })
        #expect(compiled.sequence.tracks.contains { $0.name == "文字 · subtitle" })
        #expect(compiled.sequence.tracks.contains { $0.name == "文字 · title" })

        let polished = try ThemeReelLook.applying(.cinematic, to: compiled.sequence)
        let videoTrack = try #require(polished.tracks.first { $0.kind == .video && $0.name == "V1 · 画面" })
        #expect(videoTrack.clips.allSatisfy { $0.color.contrast == 0.14 })
        let audioTrack = try #require(polished.tracks.first { $0.kind == .audio })
        #expect(audioTrack.clips[0].audio.fadeIn > .zero)
        #expect(audioTrack.clips[0].audio.fadeOut > .zero)
    }

    @Test("captions off produces no subtitle track")
    func composerWithoutCaptions() throws {
        let fixture = try catalog()
        let catalog = fixture.catalog
        let video = fixture.video
        let photo = fixture.photo
        let music = fixture.music
        let result = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: "纯风光",
                style: .cinematic,
                pacing: .slowBurn,
                editPlan: try editPlan(video: video, photo: photo, music: music),
                captions: [],
                musicAssetID: music
            ),
            catalog: catalog,
            frameRate: time(30)
        )
        #expect(!result.captionsEnabled)
        #expect(result.plan.subtitles.isEmpty)
        let compiled = try TemplateCompiler.compile(
            plan: result.plan,
            catalog: catalog,
            frameRate: time(30)
        )
        #expect(!compiled.sequence.tracks.contains { $0.name == "文字 · subtitle" })
        #expect(compiled.sequence.tracks.contains { $0.name == "A1 · 音乐" })
    }

    @Test("music shorter than the cut is rejected")
    func musicTooShort() throws {
        let video = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/theme-rain.mov"),
            duration: time(10)
        )
        let shortMusic = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/theme-short.mp3"),
            duration: time(3),
            kind: .audio
        )
        let catalog = try MediaCatalog(assets: [video, shortMusic])
        let plan = try EditPlan(
            name: "雨夜城市",
            targetDuration: time(8),
            shots: [
                EditPlanShot(assetID: video.id, sourceIn: .zero, duration: time(8))
            ],
            music: nil,
            seed: 1
        )
        #expect(throws: ThemeReelError.musicTooShort) {
            _ = try ThemeReelComposer.compose(
                ThemeReelRequest(
                    title: "雨夜城市",
                    style: .cinematic,
                    pacing: .moderate,
                    editPlan: plan,
                    captions: [],
                    musicAssetID: shortMusic.id
                ),
                catalog: catalog,
                frameRate: time(30)
            )
        }
    }

    @Test("reel look copies ids, keeps timing and leaves text untouched")
    func lookPreservesTimeline() throws {
        let fixture = try catalog()
        let catalog = fixture.catalog
        let video = fixture.video
        let photo = fixture.photo
        let music = fixture.music
        let result = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: "雨夜城市",
                style: .cinematic,
                pacing: .moderate,
                editPlan: try editPlan(video: video, photo: photo, music: music),
                captions: [ThemeCaptionLine(shotIndex: 0, text: "雨落下来")],
                musicAssetID: music
            ),
            catalog: catalog,
            frameRate: time(30)
        )
        let compiled = try TemplateCompiler.compile(
            plan: result.plan,
            catalog: catalog,
            frameRate: time(30)
        )
        let polished = try ThemeReelLook.applying(.cinematic, to: compiled.sequence)
        #expect(polished.tracks.map(\.id) == compiled.sequence.tracks.map(\.id))
        #expect(polished.tracks.map(\.kind) == compiled.sequence.tracks.map(\.kind))
        #expect(polished.duration == compiled.sequence.duration)
        #expect(polished.markers == compiled.sequence.markers)
        let textBefore = compiled.sequence.tracks
            .filter { $0.name.hasPrefix("文字") }
            .flatMap(\.clips)
        let textAfter = polished.tracks
            .filter { $0.name.hasPrefix("文字") }
            .flatMap(\.clips)
        #expect(textAfter.map(\.id) == textBefore.map(\.id))
        #expect(textAfter.allSatisfy { $0.color == .identity })
    }
    @Test("music is optional and a silent cut has no audio track")
    func composerWithoutMusic() throws {
        let fixture = try catalog()
        let plan = try EditPlan(
            name: "无声城市",
            targetDuration: time(8),
            shots: [
                EditPlanShot(assetID: fixture.video, sourceIn: .zero, duration: time(3)),
                EditPlanShot(assetID: fixture.video, sourceIn: time(3), duration: time(3)),
                EditPlanShot(assetID: fixture.photo, sourceIn: .zero, duration: time(2))
            ],
            music: nil,
            seed: 1
        )
        let result = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: "无声城市",
                style: .cinematic,
                pacing: .moderate,
                editPlan: plan,
                captions: [ThemeCaptionLine(shotIndex: 0, text: "雨落下来")],
                musicAssetID: nil
            ),
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        #expect(result.plan.musicAssetID == nil)
        #expect(result.plan.speech.count == 3)
        #expect(result.plan.subtitles.count == 1)
        #expect(result.gateFailures.isEmpty)
        let compiled = try TemplateCompiler.compile(
            plan: result.plan,
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        #expect(!compiled.sequence.tracks.contains { $0.kind == .audio })
        #expect(compiled.sequence.duration == time(8))
        let polished = try ThemeReelLook.applying(.cinematic, to: compiled.sequence)
        #expect(polished.tracks.contains { $0.kind == .audio } == false)
    }

    @Test("fallback planner fills the exact target from local visuals")
    func fallbackPlan() throws {
        let fixture = try catalog()
        let visuals = fixture.catalog.assets.filter { $0.kind != .audio }
        let plan = try ThemeFallbackPlanner.plan(
            name: "雨夜城市",
            targetDuration: time(8),
            visuals: visuals,
            style: .cinematic,
            pacing: .moderate
        )
        #expect(plan.shots.count >= 2)
        #expect(plan.shots.allSatisfy { $0.sourceIn == .zero })
        let total = plan.shots.reduce(RationalTime.zero) { partial, shot in
            (try? partial + shot.duration) ?? partial
        }
        #expect(total == time(8))
        let reel = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: plan.name,
                style: .cinematic,
                pacing: .moderate,
                editPlan: plan,
                captions: [],
                musicAssetID: nil
            ),
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        let compiled = try TemplateCompiler.compile(
            plan: reel.plan,
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        #expect(compiled.sequence.duration == time(8))
        #expect(!compiled.sequence.tracks.contains { $0.kind == .audio })
    }

    @Test("very short subtitle pieces do not break animation validation")
    func tinySubtitleCompiles() throws {
        let fixture = try catalog()
        let plan = try EditPlan(
            name: "短镜头",
            targetDuration: time(0.5),
            shots: [
                EditPlanShot(
                    assetID: fixture.video,
                    sourceIn: .zero,
                    duration: time(0.5)
                )
            ],
            music: nil,
            seed: 1
        )
        let result = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: "短镜头",
                style: .cinematic,
                pacing: .fastCut,
                editPlan: plan,
                captions: [
                    ThemeCaptionLine(
                        shotIndex: 0,
                        text: String(repeating: "风", count: 40)
                    )
                ],
                musicAssetID: nil
            ),
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        #expect(result.plan.subtitles.count > 1)
        let compiled = try TemplateCompiler.compile(
            plan: result.plan,
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        #expect(compiled.sequence.duration == time(0.5))
    }

}
