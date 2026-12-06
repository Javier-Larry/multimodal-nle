import Foundation
import Testing
import TimelineCore

private let trimAssetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
private let trimSequenceUUID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
private let trimVideoTrackUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
private let trimAudioTrackUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
private let trimFirstClipUUID = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"
private let trimSecondClipUUID = "ffffffff-ffff-4fff-8fff-ffffffffffff"
private let trimAudioClipUUID = "11111111-1111-4111-8111-111111111111"

private func makeRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func makeTrimProject() throws -> Project {
    let assetID = AssetID(rawValue: try #require(UUID(uuidString: trimAssetUUID)))
    let sequenceID = SequenceID(rawValue: try #require(UUID(uuidString: trimSequenceUUID)))
    let videoTrackID = TrackID(rawValue: try #require(UUID(uuidString: trimVideoTrackUUID)))
    let audioTrackID = TrackID(rawValue: try #require(UUID(uuidString: trimAudioTrackUUID)))
    let firstClipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))
    let secondClipID = ClipID(rawValue: try #require(UUID(uuidString: trimSecondClipUUID)))
    let audioClipID = ClipID(rawValue: try #require(UUID(uuidString: trimAudioClipUUID)))

    let firstClip = try Clip(
        id: firstClipID,
        assetID: assetID,
        sourceRange: makeRange(0, 5),
        destRange: makeRange(0, 5)
    )
    let secondClip = try Clip(
        id: secondClipID,
        assetID: assetID,
        sourceRange: makeRange(0, 5),
        destRange: makeRange(10, 15)
    )
    let audioClip = try Clip(
        id: audioClipID,
        assetID: assetID,
        sourceRange: makeRange(0, 5),
        destRange: makeRange(0, 5)
    )

    let videoTrack = try Track(id: videoTrackID, kind: .video, clips: [firstClip, secondClip])
    let audioTrack = try Track(id: audioTrackID, kind: .audio, clips: [audioClip])
    let sequence = try Sequence(id: sequenceID, name: "Sequence 1", tracks: [videoTrack, audioTrack])

    return try Project(frameRate: RationalTime(num: 24, den: 1), sequences: [sequence])
}

private func findClip(_ id: ClipID, in project: Project) -> Clip? {
    for sequence in project.sequences {
        for track in sequence.tracks {
            if let clip = track.clips.first(where: { $0.id == id }) {
                return clip
            }
        }
    }
    return nil
}

@Suite("Trim clip")
struct TrimClipTests {
    @Test("replaces source and destination ranges")
    func trimsRanges() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))
        let expectedSource = try makeRange(2, 5)
        let expectedDest = try makeRange(2, 5)

        let trimmed = try project.trimmingClip(
            clipID,
            sourceRange: expectedSource,
            destRange: expectedDest
        )

        let clip = try #require(findClip(clipID, in: trimmed))
        let original = try #require(findClip(clipID, in: project))
        #expect(clip.sourceRange == expectedSource)
        #expect(clip.destRange == expectedDest)
        #expect(clip.assetID == original.assetID)
    }

    @Test("leaves the original project unchanged")
    func leavesOriginalUnchanged() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))
        let original = try #require(findClip(clipID, in: project))

        let trimmed = try project.trimmingClip(
            clipID,
            sourceRange: makeRange(2, 5),
            destRange: makeRange(2, 5)
        )

        #expect(trimmed != project)
        #expect(original.sourceRange == (try makeRange(0, 5)))
        #expect(original.destRange == (try makeRange(0, 5)))
    }

    @Test("moves a clip into the following gap")
    func movesIntoFollowingGap() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))
        let secondID = ClipID(rawValue: try #require(UUID(uuidString: trimSecondClipUUID)))
        let expectedDest = try makeRange(5, 10)

        let trimmed = try project.trimmingClip(
            clipID,
            sourceRange: makeRange(0, 5),
            destRange: expectedDest
        )

        let moved = try #require(findClip(clipID, in: trimmed))
        let second = try #require(findClip(secondID, in: trimmed))
        #expect(moved.destRange == expectedDest)
        #expect(second.destRange == (try makeRange(10, 15)))
    }

    @Test("allows a clip to end exactly where the next clip starts")
    func allowsAdjacentEnd() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))

        let trimmed = try project.trimmingClip(
            clipID,
            sourceRange: makeRange(0, 10),
            destRange: makeRange(0, 10)
        )

        let clip = try #require(findClip(clipID, in: trimmed))
        #expect(clip.destRange.end == (try RationalTime(num: 10, den: 1)))
    }

    @Test("finds a clip on an audio track")
    func trimsAudioClip() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimAudioClipUUID)))
        let expected = try makeRange(1, 4)

        let trimmed = try project.trimmingClip(
            clipID,
            sourceRange: expected,
            destRange: expected
        )

        let clip = try #require(findClip(clipID, in: trimmed))
        #expect(clip.sourceRange == expected)
        #expect(trimmed.sequences[0].tracks.count == 2)
    }

    @Test("rejects a clip that does not exist")
    func rejectsUnknownClip() throws {
        let project = try makeTrimProject()
        let unknown = ClipID()

        #expect(throws: TimelineEditError.clipNotFound(unknown)) {
            _ = try project.trimmingClip(
                unknown,
                sourceRange: makeRange(0, 5),
                destRange: makeRange(0, 5)
            )
        }
    }

    @Test("rejects an empty source range")
    func rejectsEmptySourceRange() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))

        #expect(throws: TimelineEditError.invalidClip(.emptySourceRange)) {
            _ = try project.trimmingClip(
                clipID,
                sourceRange: makeRange(3, 3),
                destRange: makeRange(0, 0)
            )
        }
    }

    @Test("rejects mismatched durations")
    func rejectsDurationMismatch() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))

        #expect(throws: TimelineEditError.invalidClip(.clipDurationMismatch)) {
            _ = try project.trimmingClip(
                clipID,
                sourceRange: makeRange(0, 5),
                destRange: makeRange(0, 4)
            )
        }
    }

    @Test("rejects overlap with the next clip")
    func rejectsNextClipOverlap() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))

        #expect(throws: TimelineEditError.invalidClip(.overlappingClips)) {
            _ = try project.trimmingClip(
                clipID,
                sourceRange: makeRange(0, 5),
                destRange: makeRange(8, 13)
            )
        }
    }

    @Test("rejects overlap with the previous clip")
    func rejectsPreviousClipOverlap() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimSecondClipUUID)))

        #expect(throws: TimelineEditError.invalidClip(.overlappingClips)) {
            _ = try project.trimmingClip(
                clipID,
                sourceRange: makeRange(0, 5),
                destRange: makeRange(3, 8)
            )
        }
    }

    @Test("rejects moving a clip past its next neighbor")
    func rejectsOutOfOrderClip() throws {
        let project = try makeTrimProject()
        let clipID = ClipID(rawValue: try #require(UUID(uuidString: trimFirstClipUUID)))

        #expect(throws: TimelineEditError.invalidClip(.overlappingClips)) {
            _ = try project.trimmingClip(
                clipID,
                sourceRange: makeRange(0, 5),
                destRange: makeRange(16, 21)
            )
        }
    }
}
