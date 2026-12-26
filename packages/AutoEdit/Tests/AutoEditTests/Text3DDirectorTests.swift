import RenderPipeline
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Text 3D director")
struct Text3DDirectorTests {
    private func request(
        text: String = "城市夜跑",
        style: String,
        durationSeconds: Double = 2,
        width: Int = 1280,
        height: Int = 720,
        fps: Double = 30,
        transparentBackground: Bool = true
    ) -> Text3DRequest {
        Text3DRequest(
            text: text,
            style: style,
            durationSeconds: durationSeconds,
            width: width,
            height: height,
            fps: fps,
            transparentBackground: transparentBackground
        )
    }

    @Test("maps material keywords in priority order")
    func materialKeywords() throws {
        let director = Text3DDirector()

        let neon = try director.direct(request(style: "霓虹赛博科技感"))
        #expect(neon.spec.material == .neon)
        #expect(neon.spec.cameraMove == .orbit)
        #expect(neon.presetName == "neon")
        #expect(neon.spec.accent == .cyan)
        #expect(neon.spec.extrusionDepth == 0.16)
        #expect(neon.spec.glowIntensity == 1.6)
        #expect(neon.matchedKeywords.contains("霓虹"))
        #expect(neon.matchedKeywords.contains("赛博"))
        #expect(neon.matchedKeywords.contains("科技"))
        #expect(neon.summary.contains("霓虹发光"))

        let pink = try director.direct(request(style: "粉色霓虹推进"))
        #expect(pink.spec.material == .neon)
        #expect(pink.spec.cameraMove == .pushIn)
        #expect(pink.spec.accent == .pink)

        let gold = try director.direct(request(style: "金色奢华拉远"))
        #expect(gold.spec.material == .gold)
        #expect(gold.spec.cameraMove == .pullOut)
        #expect(gold.spec.accent == .gold)
        #expect(gold.spec.extrusionDepth == 0.28)

        let chrome = try director.direct(request(style: "镜面铬金属"))
        #expect(chrome.spec.material == .chrome)
        #expect(chrome.presetName == "chrome")

        let metal = try director.direct(request(style: "拉丝钛金属工业"))
        #expect(metal.spec.material == .metal)
        #expect(metal.spec.accent == .steel)

        let glass = try director.direct(request(style: "玻璃水晶透明"))
        #expect(glass.spec.material == .glass)
        #expect(glass.spec.accent == .iceBlue)

        let matte = try director.direct(request(style: "极简白哑光"))
        #expect(matte.spec.material == .matte)
        #expect(matte.spec.glowIntensity == 0)
        #expect(matte.spec.accent == .warmWhite)

        // "金属" must win chrome over gold's single-character "金".
        let plainMetal = try director.direct(request(style: "金属"))
        #expect(plainMetal.spec.material == .chrome)
    }

    @Test("maps camera keywords and falls back to chrome + orbit")
    func cameraKeywordsAndDefaults() throws {
        let director = Text3DDirector()
        let cases: [(String, Text3DCameraMove)] = [
            ("科技 环绕", .orbit),
            ("科技 旋转", .orbit),
            ("科技 推近", .pushIn),
            ("科技 zoom", .pushIn),
            ("科技 远景", .pullOut),
            ("科技 上摇", .tilt),
            ("科技 倾斜", .dramatic),
            ("科技 动感冲击", .dramatic)
        ]
        for (style, expected) in cases {
            let direction = try director.direct(request(style: style))
            #expect(direction.spec.material == .neon)
            #expect(direction.spec.cameraMove == expected, "style: \(style)")
        }
        let fallback = try director.direct(request(style: "温柔叙事"))
        #expect(fallback.spec.material == .chrome)
        #expect(fallback.spec.cameraMove == .orbit)
        #expect(fallback.presetName == "chrome")
        #expect(fallback.matchedKeywords.isEmpty)
        #expect(fallback.spec.accent == .steel)
        #expect(fallback.spec.extrusionDepth == 0.22)
    }

    @Test("explicit overrides and background options are applied")
    func overrides() throws {
        let accent = Text3DColor(red: 1, green: 0.5, blue: 0.25)
        let background = Text3DColor(red: 0.1, green: 0.2, blue: 0.3)
        let request = Text3DRequest(
            text: "标题\n第二行",
            style: "霓虹环绕",
            durationSeconds: 1.5,
            width: 640,
            height: 360,
            fps: 24,
            transparentBackground: false,
            backgroundColor: background,
            accent: accent,
            fontName: nil,
            material: .glass,
            cameraMove: .tilt,
            extrusionDepth: 0.4,
            chamferRadius: 0.08,
            glowIntensity: 2
        )
        let direction = try Text3DDirector().direct(request)
        #expect(direction.presetName == "glass")
        #expect(direction.spec.material == .glass)
        #expect(direction.spec.cameraMove == .tilt)
        #expect(direction.spec.accent == accent)
        #expect(direction.spec.backgroundColor == background)
        #expect(!direction.spec.transparentBackground)
        #expect(direction.spec.extrusionDepth == 0.4)
        #expect(direction.spec.chamferRadius == 0.08)
        #expect(direction.spec.glowIntensity == 2)
        #expect(direction.spec.frameCount == 36)
        #expect(direction.spec.lineCount == 2)
        #expect(direction.summary.contains("纯色背景"))
        #expect(direction.summary.contains("玻璃"))
    }

    @Test("same request produces identical direction")
    func deterministic() throws {
        let director = Text3DDirector()
        let first = try director.direct(request(style: "霓虹赛博科技感 推进"))
        let second = try director.direct(request(style: "霓虹赛博科技感 推进"))
        #expect(first == second)
        #expect(first.spec.frameCount == 60)
    }

    @Test("rejects invalid text, timing, size and colors")
    func invalidRequests() {
        let director = Text3DDirector()
        let invalid: [Text3DRequest] = [
            request(text: "   ", style: "科技感"),
            request(text: String(repeating: "a", count: 81), style: "科技感"),
            request(style: "科技感", durationSeconds: 0),
            request(style: "科技感", durationSeconds: -1),
            request(style: "科技感", durationSeconds: 121),
            request(style: "科技感", fps: 0),
            request(style: "科技感", fps: 240),
            request(style: "科技感", width: 321),
            request(style: "科技感", height: 32),
            Text3DRequest(
                text: "文字",
                style: "科技感",
                durationSeconds: 1,
                accent: Text3DColor(red: 2, green: 0, blue: 0)
            ),
            Text3DRequest(
                text: "文字",
                style: "科技感",
                durationSeconds: 1,
                fontName: ""
            )
        ]
        for item in invalid {
            #expect(throws: Text3DError.self) {
                _ = try director.direct(item)
            }
        }
    }
}
