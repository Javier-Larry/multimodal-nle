import Foundation
import Testing
import TimelineCore

@Suite("Nested sequences")
struct NestedSequenceTests {
    private func makeProject(
        sequences: [Sequence]
    ) throws -> Project {
        try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: sequences
        )
    }

    @Test("nested clips round-trip with their sequence reference")
    func roundTrip() throws {
        let childID = SequenceID()
        let child = try makeChildSequence(id: childID)
        let clip = try makeNestedClip(
            sequenceID: childID,
            sourceRange: try nestedRange(0, 4),
            destStart: 0,
            destEnd: 4
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [try Track(kind: .video, clips: [clip])]
        )
        let project = try makeProject(sequences: [parent, child])

        let data = try ProjectJSON.encode(project)
        let decoded = try ProjectJSON.decode(data)
        let decodedClip = try #require(decoded.sequences.first?.tracks.first?.clips.first)

        #expect(decodedClip.sourceKind == .sequence)
        #expect(decodedClip.nestedSequenceID == childID)
        #expect(decoded.schemaVersion == Project.currentSchemaVersion)
    }

    @Test("older documents decode with a nil reference")
    func legacyClipHasNoReference() throws {
        let clip = try makeNestedVideoClip()
        #expect(clip.nestedSequenceID == nil)
    }

    @Test("sequence clips require a reference and reject text")
    func referenceIsRequired() throws {
        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 2)
            )
        }
        #expect(throws: TimelineModelError.invalidText) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                text: try ClipText(content: "x"),
                nestedSequenceID: SequenceID(),
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 2)
            )
        }
    }

    @Test("non-sequence clips reject a nested reference")
    func referenceOnlyOnSequenceClips() throws {
        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .video,
                nestedSequenceID: SequenceID(),
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 2)
            )
        }
    }

    @Test("nested clips reject effects that cannot be composited yet")
    func nestedClipEffectsAreLimited() throws {
        let childID = SequenceID()

        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                nestedSequenceID: childID,
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 2),
                transform: ClipTransform(scale: 2)
            )
        }
        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                nestedSequenceID: childID,
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 2),
                blendMode: .screen
            )
        }
        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                nestedSequenceID: childID,
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 2),
                audio: try ClipAudioSettings(gain: 0.5)
            )
        }
        #expect(throws: TimelineModelError.invalidNestedSequence) {
            _ = try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                nestedSequenceID: childID,
                sourceRange: try nestedRange(0, 2),
                destRange: try nestedRange(0, 1),
                speed: try ClipSpeed(num: 2, den: 1)
            )
        }
    }

    @Test("muted nested clips are allowed so a nested edit can be silenced")
    func mutedNestedClipIsAllowed() throws {
        let clip = try makeNestedClip(
            sequenceID: SequenceID(),
            sourceRange: try nestedRange(0, 2),
            destStart: 0,
            destEnd: 2,
            audioMode: .muted
        )
        #expect(clip.audioMode == .muted)
    }

    @Test("nested clips are rejected on audio tracks")
    func nestedClipNeedsVideoTrack() throws {
        let clip = try makeNestedClip(
            sequenceID: SequenceID(),
            sourceRange: try nestedRange(0, 2),
            destStart: 0,
            destEnd: 2
        )
        #expect(throws: TimelineModelError.nestedClipOnAudioTrack(clip.id)) {
            _ = try Track(kind: .audio, clips: [clip])
        }
    }

    @Test("a transition cannot target a nested clip")
    func transitionIntoNestedClipIsRejected() throws {
        let first = try Clip(
            assetID: AssetID(),
            sourceRange: try nestedRange(0, 2),
            destRange: try nestedRange(0, 2),
            transitionOut: try Transition(
                kind: .crossDissolve,
                duration: RationalTime(num: 1, den: 2)
            )
        )
        let second = try makeNestedClip(
            sequenceID: SequenceID(),
            sourceRange: try nestedRange(0, 2),
            destStart: 2,
            destEnd: 4
        )
        #expect(throws: TimelineModelError.invalidNestedTransition) {
            _ = try Track(kind: .video, clips: [first, second])
        }
    }

}
