import Foundation
import Testing
@testable import TimelineCore

private let audioAssetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
private let audioSequenceUUID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
private let audioTrackUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
private let audioClipUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"

private func audioRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func audioTime(_ seconds: Int64) throws -> RationalTime {
    try RationalTime(num: seconds, den: 1)
}

private func audioAssetID() throws -> AssetID {
    AssetID(rawValue: try #require(UUID(uuidString: audioAssetUUID)))
}

private func makeAudioProject(mode: ClipAudioMode) throws -> Project {
    let clip = try Clip(
        id: ClipID(rawValue: try #require(UUID(uuidString: audioClipUUID))),
        assetID: audioAssetID(),
        sourceRange: audioRange(0, 10),
        destRange: audioRange(0, 10),
        audioMode: mode
    )
    let track = try Track(
        id: TrackID(rawValue: try #require(UUID(uuidString: audioTrackUUID))),
        kind: .video,
        clips: [clip]
    )
    let sequence = try Sequence(
        id: SequenceID(rawValue: try #require(UUID(uuidString: audioSequenceUUID))),
        name: "Audio mode",
        tracks: [track]
    )
    return try Project(frameRate: RationalTime(num: 30, den: 1), sequences: [sequence])
}

private func encodedObject(_ clip: Clip) throws -> [String: Any] {
    let data = try JSONEncoder().encode(clip)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite("Clip audio mode")
struct ClipAudioModeTests {
    @Test("clips keep their embedded audio by default")
    func defaultsToEmbedded() throws {
        let clip = try Clip(
            assetID: audioAssetID(),
            sourceRange: audioRange(0, 5),
            destRange: audioRange(0, 5)
        )

        #expect(clip.audioMode == .embedded)
    }

    @Test("only the non-default audio mode is encoded")
    func encodesOnlyNonDefault() throws {
        let embedded = try Clip(
            assetID: audioAssetID(),
            sourceRange: audioRange(0, 5),
            destRange: audioRange(0, 5)
        )
        let muted = try Clip(
            assetID: audioAssetID(),
            sourceRange: audioRange(0, 5),
            destRange: audioRange(0, 5),
            audioMode: .muted
        )

        #expect(try encodedObject(embedded)["audioMode"] == nil)
        #expect(try encodedObject(muted)["audioMode"] as? String == "muted")
    }

    @Test("muted audio round-trips through JSON")
    func roundTripsMuted() throws {
        let muted = try Clip(
            assetID: audioAssetID(),
            sourceRange: audioRange(0, 5),
            destRange: audioRange(0, 5),
            audioMode: .muted
        )

        let decoded = try JSONDecoder().decode(
            Clip.self,
            from: JSONEncoder().encode(muted)
        )

        #expect(decoded == muted)
    }

    @Test("a clip stored before audio mode existed decodes as embedded")
    func decodesLegacyClip() throws {
        let json = """
        {
          "id": "\(audioClipUUID)",
          "assetID": "\(audioAssetUUID)",
          "sourceRange": {
            "start": { "num": 0, "den": 1 },
            "end": { "num": 5, "den": 1 }
          },
          "destRange": {
            "start": { "num": 0, "den": 1 },
            "end": { "num": 5, "den": 1 }
          }
        }
        """

        let clip = try JSONDecoder().decode(Clip.self, from: Data(json.utf8))

        #expect(clip.audioMode == .embedded)
    }

    @Test("split keeps the audio mode on both halves")
    func splitPreservesAudioMode() throws {
        let project = try makeAudioProject(mode: .muted)
        let clip = try #require(project.sequences.first?.tracks.first?.clips.first)

        let updated = try project.splittingClip(clip.id, at: audioTime(4))
        let clips = try #require(updated.sequences.first?.tracks.first?.clips)

        #expect(clips.count == 2)
        #expect(clips.allSatisfy { $0.audioMode == .muted })
    }

    @Test("slip and trim keep the audio mode")
    func editsPreserveAudioMode() throws {
        let project = try makeAudioProject(mode: .muted)
        let clip = try #require(project.sequences.first?.tracks.first?.clips.first)

        let slipped = try project.slippingClip(clip.id, by: audioTime(1))
        let trimmed = try project.trimmingClip(
            clip.id,
            sourceRange: audioRange(0, 6),
            destRange: audioRange(0, 6)
        )

        #expect(slipped.sequences.first?.tracks.first?.clips.first?.audioMode == .muted)
        #expect(trimmed.sequences.first?.tracks.first?.clips.first?.audioMode == .muted)
    }
}

@Suite("Clip audio mode setter")
struct ClipAudioModeSetterTests {
    @Test("muting and restoring embedded audio keeps other fields")
    func toggleMute() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(
                start: RationalTime(num: 0, den: 1),
                end: RationalTime(num: 4, den: 1)
            ),
            destRange: try TimeRange(
                start: RationalTime(num: 0, den: 1),
                end: RationalTime(num: 4, den: 1)
            ),
            audio: try ClipAudioSettings(gain: 0.6)
        )
        let track = try Track(kind: .video, clips: [clip])
        let project = try Project(
            frameRate: RationalTime(num: 30, den: 1),
            sequences: [try Sequence(name: "Audio", tracks: [track])]
        )

        let muted = try project.settingClipAudioMode(clip.id, audioMode: .muted)
        let mutedClip = try #require(muted.sequences.first?.tracks.first?.clips.first)
        #expect(mutedClip.audioMode == .muted)
        #expect(mutedClip.audio.gain == 0.6)

        let restored = try muted.settingClipAudioMode(clip.id, audioMode: .embedded)
        #expect(restored.sequences.first?.tracks.first?.clips.first?.audioMode == .embedded)
    }
}
