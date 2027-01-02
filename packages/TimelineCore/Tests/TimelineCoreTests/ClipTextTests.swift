import Foundation
import Testing
import TimelineCore

private func textRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: rt(start), end: rt(end))
}

private func sampleText(_ content: String = "Hello") throws -> ClipText {
    try ClipText(content: content)
}

@Suite("Clip text and still sources")
struct ClipTextTests {
    @Test("text needs content and bounded style values")
    func validatesText() {
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "   ")
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", fontSize: 0.5)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", strokeWidth: 0.2)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: String(repeating: "a", count: 2001))
        }
    }

    @Test("legacy JSON without rich fields decodes to defaults")
    func legacyDecode() throws {
        let legacy = """
        {
          "content": "旧标题",
          "fontName": "PingFang SC",
          "fontSize": 0.08,
          "color": {"red": 1, "green": 1, "blue": 1},
          "alignment": "left",
          "strokeWidth": 0.02,
          "strokeColor": {"red": 0, "green": 0, "blue": 0},
          "backgroundColor": {"red": 0, "green": 0, "blue": 0},
          "backgroundOpacity": 0.4
        }
        """
        let text = try JSONDecoder().decode(ClipText.self, from: Data(legacy.utf8))
        #expect(text.content == "旧标题")
        #expect(text.gradientEndColor == nil)
        #expect(text.verticalAlignment == .center)
        #expect(text.backgroundCornerRadius == 0.25)
        #expect(text.backgroundPadding == 0.3)
        #expect(text.shadowColor == .black)
        #expect(text.shadowOpacity == 0)
        #expect(text.shadowBlur == 0.08)
        #expect(text.shadowOffsetX == 0)
        #expect(text.shadowOffsetY == -0.04)
        #expect(text.lineSpacing == 0.06)
        #expect(text.kerning == 0)

        let minimal = try JSONDecoder().decode(
            ClipText.self, from: Data(#"{"content":"仅内容"}"#.utf8)
        )
        #expect(minimal.fontSize == 0.1)
        #expect(minimal.alignment == .center)
        #expect(minimal.backgroundOpacity == 0.6)
        #expect(minimal.kerning == 0)
    }

    @Test("rich text style fields round-trip through JSON")
    func richTextRoundTrip() throws {
        let text = try ClipText(
            content: "富文本",
            fontName: "PingFang SC",
            fontSize: 0.12,
            color: try ClipColorRGB(red: 1, green: 0.9, blue: 0.2),
            alignment: .right,
            strokeWidth: 0.03,
            strokeColor: try ClipColorRGB(red: 0.1, green: 0.1, blue: 0.1),
            backgroundColor: try ClipColorRGB(red: 0.2, green: 0.2, blue: 0.2),
            backgroundOpacity: 0.5,
            gradientEndColor: try ClipColorRGB(red: 1, green: 0.2, blue: 0.1),
            verticalAlignment: .top,
            backgroundCornerRadius: 1.1,
            backgroundPadding: 0.9,
            shadowColor: try ClipColorRGB(red: 0, green: 0.4, blue: 0.8),
            shadowOpacity: 0.7,
            shadowBlur: 0.3,
            shadowOffsetX: 0.12,
            shadowOffsetY: 0.2,
            lineSpacing: 0.25,
            kerning: 0.4
        )
        let data = try JSONEncoder().encode(text)
        let decoded = try JSONDecoder().decode(ClipText.self, from: data)
        #expect(decoded == text)
        #expect(decoded.gradientEndColor == (try ClipColorRGB(red: 1, green: 0.2, blue: 0.1)))
        #expect(decoded.verticalAlignment == .top)
        #expect(decoded.backgroundCornerRadius == 1.1)
        #expect(decoded.backgroundPadding == 0.9)
        #expect(decoded.shadowOpacity == 0.7)
        #expect(decoded.shadowBlur == 0.3)
        #expect(decoded.shadowOffsetX == 0.12)
        #expect(decoded.shadowOffsetY == 0.2)
        #expect(decoded.lineSpacing == 0.25)
        #expect(decoded.kerning == 0.4)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"gradientEndColor\""))
        #expect(json.contains("\"verticalAlignment\":\"top\""))
        #expect(json.contains("\"kerning\""))
    }

    @Test("rich text style fields reject out-of-range and non-finite values")
    func validatesRichTextBounds() {
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", backgroundCornerRadius: 2.1)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", backgroundCornerRadius: -0.1)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", backgroundCornerRadius: .nan)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", backgroundPadding: 2.1)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", backgroundPadding: .infinity)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowOpacity: 1.1)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowOpacity: -.infinity)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowBlur: -0.01)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowBlur: .nan)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowOffsetX: 0.6)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowOffsetX: -0.6)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowOffsetY: 0.6)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", shadowOffsetY: .infinity)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", lineSpacing: 1.01)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", kerning: -0.21)
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try ClipText(content: "x", kerning: 1.01)
        }
    }

    @Test("text clips require the text source kind and allow speed")
    func sourceKindRules() throws {
        let text = try sampleText()
        let clip = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            sourceRange: try textRange(0, 3),
            destRange: try textRange(0, 3)
        )
        #expect(clip.sourceKind == .text)
        #expect(clip.text == text)

        #expect(throws: TimelineModelError.invalidText) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .video,
                text: text,
                sourceRange: try textRange(0, 3),
                destRange: try textRange(0, 3)
            )
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .text,
                sourceRange: try textRange(0, 3),
                destRange: try textRange(0, 3)
            )
        }
        let faster = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            sourceRange: try textRange(0, 3),
            destRange: try textRange(0, 6),
            speed: try ClipSpeed(num: 1, den: 2)
        )
        #expect(faster.speed == (try ClipSpeed(num: 1, den: 2)))
    }

    @Test("image clips carry no text and stay video-free")
    func imageClip() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceKind: .image,
            sourceRange: try textRange(0, 3),
            destRange: try textRange(0, 3)
        )
        #expect(clip.sourceKind == .image)
        #expect(clip.text == nil)

        let encoded = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: encoded)
        #expect(decoded == clip)
        let json = try #require(String(data: encoded, encoding: .utf8))
        #expect(json.contains("\"sourceKind\":\"image\""))
    }

    @Test("video clips omit the source kind and text")
    func videoDefaults() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try textRange(0, 3),
            destRange: try textRange(0, 3)
        )
        let json = try #require(
            String(data: try JSONEncoder().encode(clip), encoding: .utf8)
        )
        #expect(!json.contains("sourceKind"))
        #expect(!json.contains("\"text\""))
    }

    @Test("text can be edited and survives trims")
    func editText() throws {
        let text = try sampleText("First")
        let clip = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            sourceRange: try textRange(0, 3),
            destRange: try textRange(0, 3)
        )
        let track = try Track(kind: .video, clips: [clip])
        let project = try Project(
            frameRate: rt(30, 1),
            sequences: [try Sequence(name: "Text", tracks: [track])]
        )

        let updated = try project.settingClipText(
            clip.id,
            text: try sampleText("Second")
        )
        let updatedClip = try #require(
            updated.sequences.first?.tracks.first?.clips.first
        )
        #expect(updatedClip.text?.content == "Second")

        let trimmed = try updated.trimmingClip(
            clip.id,
            sourceRange: try textRange(0, 2),
            destRange: try textRange(0, 2)
        )
        #expect(
            trimmed.sequences.first?.tracks.first?.clips.first?.text?.content
                == "Second"
        )
    }
}
