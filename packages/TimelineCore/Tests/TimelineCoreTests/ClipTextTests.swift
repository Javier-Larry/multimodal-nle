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

    @Test("text clips require the text source kind and normal speed")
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
        #expect(throws: TimelineModelError.invalidSpeed) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .text,
                text: text,
                sourceRange: try textRange(0, 3),
                destRange: try textRange(0, 6),
                speed: try ClipSpeed(num: 1, den: 2)
            )
        }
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
