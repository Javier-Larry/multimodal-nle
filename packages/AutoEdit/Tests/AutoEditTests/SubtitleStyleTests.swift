// swiftlint:disable file_length
import CoreGraphics
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Subtitle style, theme presets and caption grounding")
// swiftlint:disable:next type_body_length
struct SubtitleStyleTests {
    private func time(_ seconds: Double) -> RationalTime {
        guard let value = EditTime.time(seconds: seconds, denominator: 1000) else {
            fatalError("invalid test time")
        }
        return value
    }

    private func range(_ start: Double, _ end: Double) throws -> TimeRange {
        try TimeRange(start: time(start), end: time(end))
    }

    private func compiledTextClips(
        _ plan: TemplatePlan,
        catalog: MediaCatalog
    ) throws -> [Clip] {
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: catalog,
            frameRate: time(30)
        )
        return compiled.sequence.tracks
            .filter { $0.name.hasPrefix("文字") }
            .flatMap(\.clips)
    }

    // MARK: - Presets

    @Test("theme presets differ, sit in the lower third and stay in the safe area")
    func themePresets() {
        let presets = EditStyle.allCases.map { SubtitleStyle.style(for: $0) }
        #expect(Set(presets).count == EditStyle.allCases.count)
        for preset in presets {
            #expect(SubtitleStyle.isFontAvailable(preset.fontName))
            #expect(preset.fontName == SubtitleStyle.resolvedFontName(preset.fontName))
            #expect(SubtitleStyle.fontSizeRange.contains(preset.fontSize))
            #expect(preset.fontSize >= 0.05)
            #expect(SubtitleStyle.strokeWidthRange.contains(preset.strokeWidth))
            // Lower third is positive Y; a single-line subtitle's half height
            // is fontSize * 0.6, and the text safe edge is 0.45.
            #expect(preset.positionY >= 0.28)
            #expect(preset.positionY + preset.fontSize * 0.6 <= 0.45)
            // Readability: a visible box or a visible outline must back the text.
            #expect(preset.backgroundOpacity >= 0.25 || preset.strokeWidth >= 0.004)
        }
        let cinematic = SubtitleStyle.style(for: .cinematic)
        let energetic = SubtitleStyle.style(for: .energetic)
        let vlog = SubtitleStyle.style(for: .vlog)
        let documentary = SubtitleStyle.style(for: .documentary)

        #expect(cinematic.color.red > cinematic.color.blue)
        #expect(cinematic.backgroundColor == nil)
        #expect(cinematic.strokeWidth > 0)

        #expect(energetic.color == .white)
        #expect(energetic.fontSize > cinematic.fontSize)
        #expect(energetic.strokeWidth >= 0.04)
        #expect(energetic.fontSize > vlog.fontSize)

        #expect(vlog.backgroundColor != nil)
        #expect(vlog.backgroundOpacity > 0.5)
        #expect(vlog.color.red < 0.3)

        #expect(documentary.alignment == .left)
        #expect(documentary.fontSize < energetic.fontSize)
        #expect(documentary.backgroundOpacity <= 0.4)
        #expect(documentary.strokeWidth < energetic.strokeWidth)
    }

    @Test("font names are validated and unsafe values fall back safely")
    func fontValidation() {
        #expect(SubtitleStyle(fontName: "   ").fontName == SubtitleStyle.defaultFontName)
        #expect(SubtitleStyle(fontName: "NotARealFont-XYZ").fontName == SubtitleStyle.defaultFontName)
        #expect(
            SubtitleStyle(fontName: String(repeating: "A", count: 201)).fontName
                == SubtitleStyle.defaultFontName
        )
        #expect(SubtitleStyle(fontName: "PingFangSC-Regular").fontName == "PingFangSC-Regular")

        let clamped = SubtitleStyle(
            fontSize: 9,
            strokeWidth: 9,
            backgroundOpacity: 9,
            positionY: .nan
        )
        #expect(clamped.fontSize == 0.4)
        #expect(clamped.strokeWidth == 0.1)
        #expect(clamped.backgroundOpacity == 1)
        #expect(clamped.positionY == 0.36)
        #expect(SubtitleStyle(fontSize: 0.001).fontSize == 0.02)
    }

    @Test("style survives Codable and sanitizes malformed JSON")
    func styleCodable() throws {
        let original = SubtitleStyle.style(for: .vlog)
        let data = try JSONEncoder().encode(original)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"font_name\""))
        #expect(json.contains("\"position_y\""))
        let decoded = try JSONDecoder().decode(SubtitleStyle.self, from: data)
        #expect(decoded == original)

        let malformed = Data(
            #"{"font_name":"Nope","font_size":99,"position_y":0.2,"background_opacity":5}"#.utf8
        )
        let sanitized = try JSONDecoder().decode(SubtitleStyle.self, from: malformed)
        #expect(sanitized.fontName == SubtitleStyle.defaultFontName)
        #expect(sanitized.fontSize == 0.4)
        #expect(sanitized.positionY == 0.2)
        #expect(sanitized.backgroundOpacity == 1)
    }

    // MARK: - Compiler

    @Test("compiler applies every style field to the ClipText and placement")
    // swiftlint:disable:next function_body_length
    func compilerAppliesStyle() throws {
        let custom = SubtitleStyle(
            fontName: "PingFangSC-Regular",
            fontSize: 0.09,
            color: try ClipColorRGB(red: 0.1, green: 0.8, blue: 0.9),
            alignment: .left,
            strokeWidth: 0.03,
            strokeColor: .white,
            backgroundColor: try ClipColorRGB(red: 0.05, green: 0.02, blue: 0.1),
            backgroundOpacity: 0.7,
            positionY: 0.3
        )
        let subtitle = TemplateTextClip(
            content: "雨落下来",
            destRange: try range(0.4, 1.6),
            role: .subtitle,
            positionY: -0.36,
            entrance: .fade,
            style: custom
        )
        #expect(subtitle.positionY == 0.3)
        let title = TemplateTextClip(
            content: "雨夜城市",
            destRange: try range(0, 0.4),
            role: .title,
            positionY: -0.16,
            entrance: .fade
        )
        let plan = TemplatePlan(
            title: "雨夜城市",
            template: .vlog,
            speech: [],
            overlays: [],
            texts: [title],
            subtitles: [subtitle],
            musicAssetID: nil,
            duckMusic: false,
            totalDuration: time(2),
            warnings: []
        )
        let clips = try compiledTextClips(plan, catalog: try MediaCatalog(assets: []))
        let clip = try #require(clips.first { $0.text?.content == "雨落下来" })
        let text = try #require(clip.text)
        #expect(text.fontName == "PingFangSC-Regular")
        #expect(text.fontSize == 0.09)
        #expect(text.color == custom.color)
        #expect(text.alignment == .left)
        #expect(text.strokeWidth == 0.03)
        #expect(text.strokeColor == .white)
        #expect(text.backgroundColor == custom.backgroundColor)
        #expect(text.backgroundOpacity == 0.7)
        #expect(clip.transform.positionY == 0.3)
        #expect(clip.transform.positionX == 0)
        #expect(clip.animation != nil)
    }

    @Test("unstyled text keeps the legacy role defaults and animations")
    // swiftlint:disable:next function_body_length
    func compilerKeepsLegacyDefaults() throws {
        let title = TemplateTextClip(
            content: "标题",
            destRange: try range(0, 0.5),
            role: .title,
            positionY: -0.16,
            entrance: .slideUp
        )
        let nameCard = TemplateTextClip(
            content: "小林",
            destRange: try range(0, 0.5),
            role: .nameCard,
            positionY: 0.24,
            entrance: .fade
        )
        let subtitle = TemplateTextClip(
            content: "旧字幕",
            destRange: try range(0.5, 1.5),
            role: .subtitle,
            positionY: -0.36,
            entrance: .fade
        )
        let plan = TemplatePlan(
            title: "旧样式",
            template: .vlog,
            speech: [],
            overlays: [],
            texts: [title, nameCard],
            subtitles: [subtitle],
            musicAssetID: nil,
            duckMusic: false,
            totalDuration: time(1.5),
            warnings: []
        )
        let clips = try compiledTextClips(plan, catalog: try MediaCatalog(assets: []))
        let subtitleClip = try #require(clips.first { $0.text?.content == "旧字幕" })
        let subtitleText = try #require(subtitleClip.text)
        #expect(subtitleText.fontName == "PingFangSC-Semibold")
        #expect(subtitleText.fontSize == 0.048)
        #expect(subtitleText.color == .white)
        #expect(subtitleText.alignment == .center)
        #expect(subtitleText.strokeWidth == 0)
        #expect(subtitleText.strokeColor == .black)
        #expect(subtitleText.backgroundColor == .black)
        #expect(subtitleText.backgroundOpacity == 0.5)
        #expect(subtitleClip.transform.positionY == -0.36)

        let titleClip = try #require(clips.first { $0.text?.content == "标题" })
        let titleText = try #require(titleClip.text)
        #expect(titleText.fontSize == 0.13)
        #expect(titleText.strokeWidth == 0.012)
        #expect(titleText.backgroundColor == nil)
        #expect(titleClip.transform.positionY == -0.16)
        let slideTrack = try #require(
            titleClip.animation?.tracks.first { $0.property == .positionY }
        )
        #expect(slideTrack.keyframes.count == 2)
        #expect(abs(slideTrack.keyframes[0].value - (-0.16 + 0.09)) < 0.0001)
        #expect(abs(slideTrack.keyframes[1].value - (-0.16)) < 0.0001)
        #expect(slideTrack.keyframes[1].time == time(0.2))

        let cardClip = try #require(clips.first { $0.text?.content == "小林" })
        let cardText = try #require(cardClip.text)
        #expect(cardText.fontSize == 0.055)
        #expect(cardText.backgroundColor == .black)
        #expect(cardText.backgroundOpacity == 0.55)
        #expect(cardText.strokeWidth == 0)
    }

    @Test("styled slide-up entrance ends on the style's own position")
    func styledSlideUp() throws {
        let style = SubtitleStyle.style(for: .energetic)
        let subtitle = TemplateTextClip(
            content: "开场",
            destRange: try range(0, 1),
            role: .subtitle,
            positionY: -0.36,
            entrance: .slideUp,
            style: style
        )
        let title = TemplateTextClip(
            content: "滑动",
            destRange: try range(0, 1),
            role: .title,
            positionY: -0.16,
            entrance: .fade
        )
        let plan = TemplatePlan(
            title: "滑动",
            template: .vlog,
            speech: [],
            overlays: [],
            texts: [title],
            subtitles: [subtitle],
            musicAssetID: nil,
            duckMusic: false,
            totalDuration: time(1),
            warnings: []
        )
        let clips = try compiledTextClips(plan, catalog: try MediaCatalog(assets: []))
        let clip = try #require(clips.first { $0.text?.content == "开场" })
        #expect(clip.transform.positionY == style.positionY)
        let track = try #require(clip.animation?.tracks.first { $0.property == .positionY })
        #expect(abs(track.keyframes[0].value - (style.positionY + 0.09)) < 0.0001)
        #expect(abs(track.keyframes[1].value - style.positionY) < 0.0001)
        #expect(track.keyframes[1].time == time(0.4))
    }

    @Test("TemplateTextClip round-trips with style and decodes legacy JSON")
    func textClipCodable() throws {
        let style = SubtitleStyle.style(for: .cinematic)
        let styled = TemplateTextClip(
            content: "雨落下来",
            destRange: try range(0, 2),
            role: .subtitle,
            entrance: .fade,
            style: style
        )
        let data = try JSONEncoder().encode(styled)
        let decoded = try JSONDecoder().decode(TemplateTextClip.self, from: data)
        #expect(decoded == styled)
        #expect(decoded.style == style)
        #expect(decoded.positionY == style.positionY)

        let legacy = TemplateTextClip(
            content: "旧标题",
            destRange: try range(0, 1),
            role: .title,
            positionY: -0.16,
            entrance: .slideUp
        )
        let legacyData = try JSONEncoder().encode(legacy)
        let decodedLegacy = try JSONDecoder().decode(TemplateTextClip.self, from: legacyData)
        #expect(decodedLegacy == legacy)
        #expect(decodedLegacy.style == nil)
        #expect(decodedLegacy.positionY == -0.16)
    }

    // MARK: - Composer / SubtitleBuilder integration

    private struct ReelFixture {
        let plan: TemplatePlan
        let catalog: MediaCatalog
    }

    private func reelFixture(
        style: EditStyle,
        caption: String = "雨落下来",
        textStyle: SubtitleStyle? = nil
    ) throws -> ReelFixture {
        let video = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/style-rain.mov"),
            duration: time(10)
        )
        let catalog = try MediaCatalog(assets: [video])
        let editPlan = try EditPlan(
            name: "雨夜城市",
            targetDuration: time(2),
            shots: [
                EditPlanShot(assetID: video.id, sourceIn: .zero, duration: time(2))
            ],
            music: nil,
            seed: 1
        )
        let result = try ThemeReelComposer.compose(
            ThemeReelRequest(
                title: "雨夜城市",
                style: style,
                pacing: .moderate,
                editPlan: editPlan,
                captions: [ThemeCaptionLine(shotIndex: 0, text: caption)],
                musicAssetID: nil,
                textStyle: textStyle
            ),
            catalog: catalog,
            frameRate: time(30)
        )
        return ReelFixture(plan: result.plan, catalog: catalog)
    }

    @Test("theme reel subtitles follow the theme preset while titles stay unchanged")
    func composerUsesThemeStyle() throws {
        for style in EditStyle.allCases {
            let fixture = try reelFixture(style: style)
            let preset = SubtitleStyle.style(for: style)
            #expect(fixture.plan.subtitles.count == 1)
            #expect(fixture.plan.subtitles[0].style == preset)
            #expect(fixture.plan.subtitles[0].positionY == preset.positionY)

            let compiled = try TemplateCompiler.compile(
                plan: fixture.plan,
                catalog: fixture.catalog,
                frameRate: time(30)
            )
            let subtitleClip = try #require(
                compiled.sequence.tracks.first { $0.name == "文字 · subtitle" }?.clips.first
            )
            let text = try #require(subtitleClip.text)
            #expect(text.fontName == preset.fontName)
            #expect(text.fontSize == preset.fontSize)
            #expect(text.color == preset.color)
            #expect(text.alignment == preset.alignment)
            #expect(text.strokeWidth == preset.strokeWidth)
            #expect(text.strokeColor == preset.strokeColor)
            #expect(text.backgroundColor == preset.backgroundColor)
            #expect(text.backgroundOpacity == preset.backgroundOpacity)
            #expect(subtitleClip.transform.positionY == preset.positionY)
            #expect(subtitleClip.transform.positionY > 0.3)
            // Titles keep the legacy centred look regardless of theme style.
            let titleClip = try #require(
                compiled.sequence.tracks.first { $0.name == "文字 · title" }?.clips.first
            )
            let titleText = try #require(titleClip.text)
            #expect(titleClip.transform.positionY == -0.16)
            #expect(titleText.fontName == "PingFangSC-Semibold")
            #expect(titleText.fontSize == 0.13)
            #expect(titleText.color == .white)
            #expect(titleText.strokeWidth == 0.012)
            #expect(titleText.backgroundColor == nil)
        }
    }

    @Test("explicit textStyle override wins over the theme preset")
    func explicitOverride() throws {
        let override = SubtitleStyle(
            fontName: "PingFangSC-Regular",
            fontSize: 0.1,
            color: try ClipColorRGB(red: 0.95, green: 0.2, blue: 0.2),
            alignment: .right,
            strokeWidth: 0.05,
            strokeColor: .white,
            backgroundColor: try ClipColorRGB(red: 0.1, green: 0.1, blue: 0.1),
            backgroundOpacity: 0.8,
            positionY: 0.3
        )
        #expect(override != SubtitleStyle.style(for: .cinematic))
        let fixture = try reelFixture(style: .cinematic, textStyle: override)
        #expect(fixture.plan.subtitles[0].style == override)
        #expect(fixture.plan.subtitles[0].positionY == 0.3)
        let compiled = try TemplateCompiler.compile(
            plan: fixture.plan,
            catalog: fixture.catalog,
            frameRate: time(30)
        )
        let clip = try #require(
            compiled.sequence.tracks.first { $0.name == "文字 · subtitle" }?.clips.first
        )
        let text = try #require(clip.text)
        #expect(text.fontName == "PingFangSC-Regular")
        #expect(text.fontSize == 0.1)
        #expect(text.color.red == 0.95)
        #expect(text.alignment == .right)
        #expect(text.strokeWidth == 0.05)
        #expect(text.strokeColor == .white)
        #expect(text.backgroundColor?.red == 0.1)
        #expect(text.backgroundOpacity == 0.8)
        #expect(clip.transform.positionY == 0.3)
    }

    @Test("SubtitleBuilder keeps legacy defaults and propagates an explicit style")
    func builderStyle() throws {
        let style = SubtitleStyle.style(for: .energetic)
        let window = try range(0, 2)
        let styled = SubtitleBuilder.split(
            text: "这是一句很长的字幕内容用来测试拆分逻辑",
            destination: window,
            maxCharacters: 8,
            style: style
        )
        #expect(styled.count > 1)
        #expect(
            styled.allSatisfy {
                $0.role == .subtitle && $0.style == style && $0.positionY == style.positionY
            }
        )
        let legacy = SubtitleBuilder.split(
            text: "短句",
            destination: window,
            maxCharacters: 8
        )
        #expect(legacy.first?.style == nil)
        #expect(legacy.first?.positionY == -0.36)
    }

    // MARK: - Caption grounding

    private func captionRequest(
        prompt: String,
        title: String = "雨夜城市",
        mode: ThemeCaptionMode = .auto,
        shots: [ThemeCaptionShot]? = nil
    ) -> ThemeCaptionRequest {
        ThemeCaptionRequest(
            prompt: prompt,
            title: title,
            reference: "",
            style: .cinematic,
            pacing: .moderate,
            mode: mode,
            shots: shots ?? [
                ThemeCaptionShot(index: 0, duration: time(2), label: "rain.mov"),
                ThemeCaptionShot(index: 1, duration: time(2), label: "street.mov")
            ]
        )
    }

    @Test("prompt-echo and theme-template captions are rejected by parse")
    func echoRejections() {
        let shortPrompt = captionRequest(prompt: "雨夜城市")
        #expect(throws: ThemeCaptionError.promptEcho(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"雨夜城市"}]}"#,
                request: shortPrompt
            )
        }
        #expect(throws: ThemeCaptionError.promptEcho(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"雨夜城市的灯火"}]}"#,
                request: shortPrompt
            )
        }
        let longPrompt = captionRequest(prompt: "用这些素材做一条雨夜城市短片，加字幕")
        #expect(throws: ThemeCaptionError.promptEcho(1)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":1,"text":"用这些素材做一条雨夜城市短片，加字幕！"}]}"#,
                request: longPrompt
            )
        }
        #expect(throws: ThemeCaptionError.titleEcho(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"雨夜城市"}]}"#,
                request: longPrompt
            )
        }
        #expect(throws: ThemeCaptionError.themeTemplateEcho(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"以雨夜城市为主题"}]}"#,
                request: longPrompt
            )
        }
        #expect(throws: ThemeCaptionError.themeTemplateEcho(0)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":0,"text":"本期主题是城市夜晚"}]}"#,
                request: longPrompt
            )
        }
        #expect(throws: ThemeCaptionError.themeTemplateEcho(1)) {
            try ThemeCaptionPlanner.parse(
                #"{"captions":[{"shot":1,"text":"This video is about a rainy night"}]}"#,
                request: longPrompt
            )
        }
    }

    @Test("on-theme captions that describe a shot are still accepted")
    func groundedCaptionsAccepted() throws {
        let shortPrompt = captionRequest(prompt: "雨夜城市")
        let parsed = try ThemeCaptionPlanner.parse(
            #"{"captions":[{"shot":0,"text":"雨落下来"},{"shot":1,"text":"灯火醒着"}]}"#,
            request: shortPrompt
        )
        #expect(parsed.captions.map(\.text) == ["雨落下来", "灯火醒着"])

        let longPrompt = captionRequest(prompt: "用这些素材做一条雨夜城市短片，加字幕")
        let themed = try ThemeCaptionPlanner.parse(
            #"{"captions":[{"shot":0,"text":"雨夜城市的灯火"}]}"#,
            request: longPrompt
        )
        #expect(themed.captions.first?.text == "雨夜城市的灯火")
    }

    @Test("an echoed caption triggers the one-time repair with the previous reply")
    func echoRepair() throws {
        let request = captionRequest(prompt: "做一条关于城市夜晚的短片", title: "雨夜城市")
        var seen: [[AgentMessage]] = []
        var replies = [
            #"{"captions":[{"shot":0,"text":"以雨夜城市为主题"}]}"#,
            #"{"captions":[{"shot":0,"text":"雨落下来"},{"shot":1,"text":"灯火醒着"}]}"#
        ]
        let result = try ThemeCaptionPlanner().plan(request: request) { messages in
            seen.append(messages)
            return replies.removeFirst()
        }
        #expect(seen.count == 2)
        #expect(seen[0].count == 2)
        #expect(seen[0][0].role == .system)
        #expect(seen[0][0].content == ThemeCaptionPlanner.systemPrompt)
        #expect(seen[0][1].role == .user)
        #expect(seen[1].count == 4)
        #expect(seen[1][2].role == .assistant)
        #expect(seen[1][2].content?.contains("以雨夜城市为主题") == true)
        let repair = try #require(seen[1].last?.content)
        #expect(repair.contains("did not pass validation"))
        #expect(repair.contains("以…为主题"))
        #expect(result.captions.map(\.text) == ["雨落下来", "灯火醒着"])
        #expect(result.warnings.isEmpty)
    }

    @Test("an echoed caption that is still echoed after repair is rejected")
    func echoRepairFails() {
        let request = captionRequest(prompt: "雨夜城市")
        var calls = 0
        #expect(throws: ThemeCaptionError.promptEcho(0)) {
            _ = try ThemeCaptionPlanner().plan(request: request) { _ in
                calls += 1
                return #"{"captions":[{"shot":0,"text":"雨夜城市"}]}"#
            }
        }
        #expect(calls == 2)
    }

    @Test("prompt instructions forbid echoing the brief and demand grounded captions")
    func systemPromptGrounding() throws {
        let prompt = ThemeCaptionPlanner.systemPrompt
        #expect(prompt.contains("THEME"))
        #expect(prompt.lowercased().contains("never caption copy"))
        #expect(prompt.contains("以…为主题"))
        #expect(prompt.lowercased().contains("never quote, paraphrase or echo"))
        #expect(prompt.lowercased().contains("actually visible or audible"))

        let request = captionRequest(
            prompt: "用这些素材剪一条雨夜氛围片，加字幕",
            shots: [
                ThemeCaptionShot(
                    index: 0,
                    duration: time(2),
                    label: "street.mov",
                    description: "城市夜景，雨中的霓虹街道",
                    transcript: "雨下了一整夜",
                    sceneLabels: ["霓虹", "雨夜"]
                )
            ]
        )
        let user = try ThemeCaptionPlanner.userPrompt(request)
        #expect(user.contains("街道"))
        #expect(user.contains("城市夜景，雨中的霓虹街道"))
        #expect(user.contains("雨下了一整夜"))
        #expect(user.contains("霓虹"))
        #expect(user.contains("street.mov"))
        #expect(user.contains("sceneLabels"))
        #expect(user.contains("description"))
        #expect(user.contains("transcript"))
    }

    @Test("caption gate reports structured echo and ungrounded findings")
    // swiftlint:disable:next function_body_length
    func captionGateFindings() {
        let labelOnly = captionRequest(prompt: "雨夜城市", title: "雨夜城市")
        let echo = CaptionGate.inspect(
            [ThemeCaptionLine(shotIndex: 0, text: "雨夜城市")],
            request: labelOnly
        )
        #expect(echo.map(\.kind) == [.promptEcho])
        #expect(echo.first?.shotIndex == 0)
        #expect(echo.first?.caption == "雨夜城市")
        #expect(echo.first?.message.isEmpty == false)
        // Without richer shot context, grounding warnings are not raised.
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "雪山之巅")],
                request: labelOnly
            ).isEmpty
        )

        let templateRequest = captionRequest(
            prompt: "做一条关于城市夜晚的短片",
            title: "城市夜晚"
        )
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "以城市夜晚为主题")],
                request: templateRequest
            ).map(\.kind) == [.themeTemplate]
        )
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "城市夜晚")],
                request: templateRequest
            ).map(\.kind) == [.titleEcho]
        )

        let rich = captionRequest(
            prompt: "用这些素材剪一条雨夜氛围片，加字幕",
            shots: [
                ThemeCaptionShot(
                    index: 0,
                    duration: time(2),
                    label: "street.mov",
                    description: "城市夜景，雨中的霓虹街道",
                    sceneLabels: ["霓虹", "雨夜"]
                )
            ]
        )
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "雪山之巅")],
                request: rich
            ).map(\.kind) == [.ungrounded]
        )
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "霓虹在雨里亮起")],
                request: rich
            ).isEmpty
        )

        let english = captionRequest(
            prompt: "Make a moody night reel with captions",
            title: "Night Rain",
            shots: [
                ThemeCaptionShot(
                    index: 0,
                    duration: time(2),
                    description: "City skyline in the rain at night"
                )
            ]
        )
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "Snow mountain peak")],
                request: english
            ).map(\.kind) == [.ungrounded]
        )
        #expect(
            CaptionGate.inspect(
                [ThemeCaptionLine(shotIndex: 0, text: "Rain on the skyline")],
                request: english
            ).isEmpty
        )
    }

    @Test("ungrounded captions trigger one repair, then feed back as warnings")
    func groundingRepair() throws {
        let shots = [
            ThemeCaptionShot(
                index: 0,
                duration: time(2),
                label: "street.mov",
                description: "城市夜景，雨中的霓虹街道",
                sceneLabels: ["霓虹", "雨夜"]
            ),
            ThemeCaptionShot(
                index: 1,
                duration: time(2),
                label: "rain.mov",
                description: "屋檐滴雨的特写"
            )
        ]
        let request = captionRequest(
            prompt: "用这些素材剪一条雨夜氛围片，加字幕",
            shots: shots
        )
        var calls = 0
        var replies = [
            #"{"captions":[{"shot":0,"text":"雪山之巅"},{"shot":1,"text":"海边的日出"}]}"#,
            #"{"captions":[{"shot":0,"text":"霓虹在雨里亮起"},{"shot":1,"text":"屋檐滴着雨"}]}"#
        ]
        let result = try ThemeCaptionPlanner().plan(request: request) { messages in
            calls += 1
            if calls == 2 {
                let repair = messages.last?.content ?? ""
                #expect(repair.contains("Findings:"))
                #expect(repair.contains("雪山之巅"))
                #expect(repair.contains("did not pass validation"))
            }
            return replies.removeFirst()
        }
        #expect(calls == 2)
        #expect(result.captions.map(\.text) == ["霓虹在雨里亮起", "屋檐滴着雨"])
        #expect(result.warnings.isEmpty)
    }

    @Test("weak grounding never fails the cut: second attempt returns warnings")
    func groundingWarningsNonFatal() throws {
        let request = captionRequest(
            prompt: "剪一条城市夜晚短片",
            title: "城市夜晚",
            shots: [
                ThemeCaptionShot(
                    index: 0,
                    duration: time(2),
                    label: "street.mov",
                    description: "城市夜景，雨中的霓虹街道"
                )
            ]
        )
        var calls = 0
        let reply = #"{"captions":[{"shot":0,"text":"雪山之巅"}]}"#
        let result = try ThemeCaptionPlanner().plan(request: request) { _ in
            calls += 1
            return reply
        }
        #expect(calls == 2)
        #expect(result.captions.map(\.text) == ["雪山之巅"])
        #expect(result.warnings.count == 1)
        #expect(result.warnings.first?.kind == .ungrounded)
        #expect(result.warnings.first?.shotIndex == 0)
    }

    @Test("shot list builder slices transcript to the source range used")
    func shotListBuilder() throws {
        let video = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/rain-street.mov"),
            duration: time(10)
        )
        let catalog = try MediaCatalog(assets: [video])
        let editPlan = try EditPlan(
            name: "雨夜",
            targetDuration: time(4),
            shots: [
                EditPlanShot(
                    assetID: video.id,
                    sourceIn: time(2),
                    duration: time(4)
                )
            ],
            music: nil,
            seed: 1
        )
        let analysis = SemanticAnalysis(
            assetID: video.id.description,
            path: video.url.path,
            duration: 10,
            transcript: [
                SemanticTranscriptSegment(start: 0.2, end: 1.5, text: "开场白", words: []),
                SemanticTranscriptSegment(start: 2.5, end: 3.5, text: "雨下了一整夜", words: []),
                SemanticTranscriptSegment(start: 5.0, end: 5.8, text: "霓虹还亮着", words: []),
                SemanticTranscriptSegment(start: 7.0, end: 8.0, text: "后面的内容", words: [])
            ],
            scenes: [],
            embeddedScenes: 0,
            whisperModel: nil,
            embedModel: nil
        )
        let shots = ThemeCaptionShot.list(
            for: editPlan,
            catalog: catalog,
            analyses: [video.id: analysis]
        )
        #expect(shots.count == 1)
        #expect(shots[0].index == 0)
        #expect(shots[0].duration == time(4))
        #expect(shots[0].label == "rain-street.mov")
        #expect(shots[0].transcript == "雨下了一整夜 霓虹还亮着")
        #expect(shots[0].description == nil)
        #expect(shots[0].sceneLabels.isEmpty)
    }
}
