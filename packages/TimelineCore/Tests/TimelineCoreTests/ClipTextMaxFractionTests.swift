import Foundation
import Testing
import TimelineCore

@Suite("Clip text frame bounds")
struct ClipTextMaxFractionTests {
    @Test("legacy JSON without frame fractions decodes to nil")
    func legacyDecodeDefaults() throws {
        let legacy = """
        {
          "content": "旧标题",
          "fontSize": 0.08,
          "alignment": "left"
        }
        """
        let text = try JSONDecoder().decode(
            ClipText.self, from: Data(legacy.utf8)
        )
        #expect(text.maxWidthFraction == nil)
        #expect(text.maxHeightFraction == nil)
        #expect(text.fontSize == 0.08)
        #expect(text.kerning == 0)
    }

    @Test("max frame fractions persist through project JSON round-trip")
    func roundTrip() throws {
        let text = try ClipText(
            content: "画幅限制",
            maxWidthFraction: 0.7,
            maxHeightFraction: 0.5
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            sourceRange: try TimeRange(start: rt(0), end: rt(3)),
            destRange: try TimeRange(start: rt(0), end: rt(3))
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Text", tracks: [track])
        let project = try Project(frameRate: rt(30, 1), sequences: [sequence])
        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        let decodedText = try #require(
            decoded.sequences.first?.tracks.first?.clips.first?.text
        )
        #expect(decodedText == text)
        #expect(decodedText.maxWidthFraction == 0.7)
        #expect(decodedText.maxHeightFraction == 0.5)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"maxWidthFraction\":0.7"))
        #expect(json.contains("\"maxHeightFraction\":0.5"))
    }

    @Test("max frame fractions accept the open-closed unit interval")
    func validatesBounds() throws {
        let upper = try ClipText(
            content: "x", maxWidthFraction: 1, maxHeightFraction: 0.05
        )
        #expect(upper.maxWidthFraction == 1)
        #expect(upper.maxHeightFraction == 0.05)

        for invalid in [0.0, -0.1, 1.01, .nan, .infinity, -.infinity] {
            #expect(throws: TimelineModelError.invalidText) {
                _ = try ClipText(content: "x", maxWidthFraction: invalid)
            }
            #expect(throws: TimelineModelError.invalidText) {
                _ = try ClipText(content: "x", maxHeightFraction: invalid)
            }
        }
    }
}
