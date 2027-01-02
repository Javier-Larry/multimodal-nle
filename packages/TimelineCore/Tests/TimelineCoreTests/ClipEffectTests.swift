import Foundation
import Testing
import TimelineCore

@Suite("Clip effects")
struct ClipEffectTests {
    private func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
        try TimeRange(
            start: RationalTime(num: start, den: 1),
            end: RationalTime(num: end, den: 1)
        )
    }

    @Test("effect parameters are validated per kind")
    func validation() throws {
        let blur = try ClipEffect(kind: .blur, amount: 8)
        #expect(blur.amount == 8)
        #expect(blur.intensity == 1)
        #expect(throws: TimelineModelError.invalidEffect) {
            _ = try ClipEffect(kind: .blur, amount: -1)
        }
        #expect(throws: TimelineModelError.invalidEffect) {
            _ = try ClipEffect(kind: .vignette, amount: 2)
        }
        #expect(throws: TimelineModelError.invalidEffect) {
            _ = try ClipEffect(kind: .pixelate, amount: 0.5)
        }
        #expect(throws: TimelineModelError.invalidEffect) {
            _ = try ClipEffect(kind: .glow, amount: 8, intensity: 5)
        }
        #expect(throws: TimelineModelError.invalidEffect) {
            _ = try ClipEffect(kind: .halftone, amount: 8, angle: 361)
        }
        #expect(throws: TimelineModelError.invalidEffect) {
            _ = try ClipEffect(kind: .grain, amount: 0.2, seed: -1)
        }
    }

    @Test("older clips without effects still decode")
    func legacyDecode() throws {
        let clipID = UUID()
        let assetID = UUID()
        let json = """
        {
          "id": "\(clipID.uuidString)",
          "assetID": "\(assetID.uuidString)",
          "sourceRange": {"start":{"num":0,"den":1},"end":{"num":5,"den":1}},
          "destRange": {"start":{"num":0,"den":1},"end":{"num":5,"den":1}}
        }
        """
        let clip = try JSONDecoder().decode(Clip.self, from: Data(json.utf8))
        #expect(clip.effects.isEmpty)
    }

    @Test("effects round-trip and edit through the project setter")
    func setterAndRoundTrip() throws {
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: range(0, 5),
            destRange: range(0, 5)
        )
        let track = try Track(id: TrackID(), kind: .video, clips: [clip])
        let sequence = try Sequence(
            id: SequenceID(),
            name: "Effects",
            tracks: [track]
        )
        let project = try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: [sequence]
        )
        let glow = try ClipEffect(kind: .glow, amount: 12, intensity: 1.5)
        let vignette = try ClipEffect(kind: .vignette, amount: 0.4)
        let updated = try project.settingClipEffects(
            clip.id,
            effects: [glow, vignette]
        )
        let stored = try #require(
            updated.sequences.first?.tracks.first?.clips.first
        )
        #expect(stored.effects == [glow, vignette])
        #expect(project.sequences.first?.tracks.first?.clips.first?.effects.isEmpty == true)
        let data = try JSONEncoder().encode(stored)
        let decoded = try JSONDecoder().decode(Clip.self, from: data)
        #expect(decoded.effects == [glow, vignette])
    }

    @Test("more than sixteen effects are rejected")
    func limit() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: range(0, 5),
            destRange: range(0, 5)
        )
        let track = try Track(id: TrackID(), kind: .video, clips: [clip])
        let sequence = try Sequence(id: SequenceID(), name: "Limit", tracks: [track])
        let project = try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: [sequence]
        )
        let effects = try (0..<17).map { _ in
            try ClipEffect(kind: .blur, amount: 4)
        }
        #expect(throws: TimelineEditError.self) {
            _ = try project.settingClipEffects(clip.id, effects: effects)
        }
    }
}
