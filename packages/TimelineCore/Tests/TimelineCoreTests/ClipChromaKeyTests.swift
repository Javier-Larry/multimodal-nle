import Foundation
import Testing
import TimelineCore

private func keyRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: rt(start), end: rt(end))
}

private func keyProject(_ clip: Clip) throws -> Project {
    let track = try Track(kind: .video, clips: [clip])
    return try Project(
        frameRate: rt(30),
        sequences: [try Sequence(name: "Key", tracks: [track])]
    )
}

private func onlyKeyClip(in project: Project) throws -> Clip {
    try #require(project.sequences.first?.tracks.first?.clips.first)
}

@Suite("Clip chroma key")
struct ClipChromaKeyTests {
    @Test("no key is the default and stays out of JSON")
    func defaults() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try keyRange(0, 4),
            destRange: try keyRange(0, 4)
        )

        #expect(clip.chromaKey == nil)
        #expect(clip.masks.isEmpty)
        let text = try #require(
            String(data: try JSONEncoder().encode(clip), encoding: .utf8)
        )
        #expect(!text.contains("\"chromaKey\""))
        #expect(!text.contains("\"masks\""))
    }

    @Test("rejects invalid key colors and thresholds")
    func rejectsInvalidKey() {
        #expect(throws: TimelineModelError.invalidChromaKey) {
            _ = try ClipColorRGB(red: -0.1, green: 0.8, blue: 0.2)
        }
        #expect(throws: TimelineModelError.invalidChromaKey) {
            _ = try ClipColorRGB(red: 0.1, green: .nan, blue: 0.2)
        }
        #expect(throws: TimelineModelError.invalidChromaKey) {
            _ = try ClipChromaKey(keyColor: .green, tolerance: 1.1)
        }
        #expect(throws: TimelineModelError.invalidChromaKey) {
            _ = try ClipChromaKey(keyColor: .green, softness: -0.1)
        }
        #expect(throws: TimelineModelError.invalidChromaKey) {
            _ = try ClipChromaKey(keyColor: .green, spill: 2)
        }
    }

    @Test("JSON round-trips the key and omits default thresholds")
    func jsonRoundTrip() throws {
        let key = try ClipChromaKey(
            keyColor: try ClipColorRGB(red: 0.1, green: 0.9, blue: 0.2),
            tolerance: 0.3,
            softness: 0.2,
            spill: 0.7
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try keyRange(0, 4),
            destRange: try keyRange(0, 4),
            chromaKey: key
        )

        let data = try JSONEncoder().encode(clip)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded == clip)

        let defaultKey = try ClipChromaKey(keyColor: .green)
        let defaultText = try #require(
            String(
                data: try JSONEncoder().encode(defaultKey),
                encoding: .utf8
            )
        )
        #expect(!defaultText.contains("\"tolerance\""))
        #expect(!defaultText.contains("\"softness\""))
        #expect(!defaultText.contains("\"spill\""))
    }

    @Test("decoding rejects an invalid key")
    func decoderRejectsInvalidKey() {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                ClipChromaKey.self,
                from: Data(#"{"keyColor":{"red":0,"green":2,"blue":0}}"#.utf8)
            )
        }
    }

    @Test("edits and setters preserve or replace the key")
    func editsPreserveKey() throws {
        let key = try ClipChromaKey(
            keyColor: .green,
            tolerance: 0.2,
            softness: 0.1,
            spill: 0.5
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try keyRange(0, 4),
            destRange: try keyRange(0, 4),
            chromaKey: key
        )
        let project = try keyProject(clip)

        let split = try project.splittingClip(clip.id, at: rt(2))
        let parts = try #require(split.sequences.first?.tracks.first?.clips)
        #expect(parts.count == 2)
        #expect(parts.allSatisfy { $0.chromaKey == key })

        let trimmed = try project.trimmingClip(
            clip.id,
            sourceRange: try keyRange(1, 4),
            destRange: try keyRange(1, 4)
        )
        #expect(try onlyKeyClip(in: trimmed).chromaKey == key)

        let faster = try project.settingClipSpeed(
            clip.id,
            to: try ClipSpeed(num: 2, den: 1)
        )
        #expect(try onlyKeyClip(in: faster).chromaKey == key)

        let replaced = try project.settingClipChromaKey(
            clip.id,
            chromaKey: nil
        )
        #expect(try onlyKeyClip(in: replaced).chromaKey == nil)

        let restored = try replaced.settingClipChromaKey(clip.id, chromaKey: key)
        #expect(try onlyKeyClip(in: restored).chromaKey == key)
    }
}
