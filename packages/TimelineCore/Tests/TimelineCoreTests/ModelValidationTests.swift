import Foundation
import Testing
import TimelineCore

private func makeRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func makeClip(
    source: TimeRange,
    dest: TimeRange,
    id: ClipID = ClipID(),
    asset: AssetID = AssetID()
) throws -> Clip {
    try Clip(id: id, assetID: asset, sourceRange: source, destRange: dest)
}

@Suite("Clip model")
struct ClipModelTests {
    @Test("accepts equal source and destination durations")
    func acceptsEqualDurations() throws {
        let source = try makeRange(0, 5)
        let dest = try makeRange(10, 15)
        let clip = try makeClip(source: source, dest: dest)

        #expect(clip.sourceRange.duration == clip.destRange.duration)
    }

    @Test("rejects an empty source range")
    func rejectsEmptySourceRange() throws {
        let source = try makeRange(0, 0)
        let dest = try makeRange(0, 0)

        #expect(throws: TimelineModelError.emptySourceRange) {
            _ = try makeClip(source: source, dest: dest)
        }
    }

    @Test("rejects mismatched source and destination durations")
    func rejectsDurationMismatch() throws {
        let source = try makeRange(0, 5)
        let dest = try makeRange(0, 4)

        #expect(throws: TimelineModelError.clipDurationMismatch) {
            _ = try makeClip(source: source, dest: dest)
        }
    }
}

@Suite("Track model")
struct TrackModelTests {
    @Test("accepts adjacent clips")
    func acceptsAdjacentClips() throws {
        let first = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5))
        let second = try makeClip(source: makeRange(5, 10), dest: makeRange(5, 10))
        let track = try Track(kind: .video, clips: [first, second])

        #expect(track.clips.count == 2)
    }

    @Test("accepts a positive gap")
    func acceptsPositiveGap() throws {
        let first = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5))
        let second = try makeClip(source: makeRange(5, 8), dest: makeRange(7, 10))
        let track = try Track(kind: .audio, clips: [first, second])

        #expect(track.clips.count == 2)
    }

    @Test("rejects overlapping clips")
    func rejectsOverlappingClips() throws {
        let first = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5))
        let second = try makeClip(source: makeRange(5, 7), dest: makeRange(4, 6))

        #expect(throws: TimelineModelError.overlappingClips) {
            _ = try Track(kind: .video, clips: [first, second])
        }
    }

    @Test("rejects clips stored out of order")
    func rejectsOutOfOrderClips() throws {
        let first = try makeClip(source: makeRange(0, 5), dest: makeRange(5, 10))
        let second = try makeClip(source: makeRange(5, 9), dest: makeRange(0, 4))

        #expect(throws: TimelineModelError.overlappingClips) {
            _ = try Track(kind: .video, clips: [first, second])
        }
    }

    @Test("rejects duplicate clip IDs")
    func rejectsDuplicateClipIDs() throws {
        let uuid = try #require(UUID(uuidString: "11111111-1111-4111-8111-111111111111"))
        let id = ClipID(rawValue: uuid)
        let first = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5), id: id)
        let second = try makeClip(source: makeRange(5, 10), dest: makeRange(5, 10), id: id)

        #expect(throws: TimelineModelError.duplicateClipID(id)) {
            _ = try Track(kind: .video, clips: [first, second])
        }
    }

    @Test("allows an empty track")
    func allowsEmptyTrack() throws {
        let track = try Track(kind: .video)

        #expect(track.clips.isEmpty)
    }
}

@Suite("Sequence model")
struct SequenceModelTests {
    @Test("accepts a nil frame-rate override")
    func acceptsNilFrameRate() throws {
        let sequence = try Sequence(name: "Sequence", frameRate: nil)

        #expect(sequence.frameRate == nil)
    }

    @Test("accepts a positive frame-rate override")
    func acceptsPositiveFrameRate() throws {
        let sequence = try Sequence(name: "Sequence", frameRate: RationalTime(num: 30, den: 1))

        #expect(sequence.frameRate == (try RationalTime(num: 30, den: 1)))
    }

    @Test("rejects non-positive frame rates", arguments: [0, -1])
    func rejectsNonPositiveFrameRate(num: Int64) throws {
        let frameRate = try RationalTime(num: num, den: 1)

        #expect(throws: TimelineModelError.nonPositiveFrameRate) {
            _ = try Sequence(name: "Sequence", frameRate: frameRate)
        }
    }

    @Test("rejects duplicate track IDs")
    func rejectsDuplicateTrackIDs() throws {
        let uuid = try #require(UUID(uuidString: "22222222-2222-4222-8222-222222222222"))
        let id = TrackID(rawValue: uuid)
        let first = try Track(id: id, kind: .video)
        let second = try Track(id: id, kind: .audio)

        #expect(throws: TimelineModelError.duplicateTrackID(id)) {
            _ = try Sequence(name: "Sequence", tracks: [first, second])
        }
    }

    @Test("accepts one video and one audio track")
    func acceptsVideoAndAudioTracks() throws {
        let sequence = try Sequence(
            name: "Sequence",
            tracks: [try Track(kind: .video), try Track(kind: .audio)]
        )

        #expect(sequence.tracks.count == 2)
    }
}

@Suite("Project model")
struct ProjectModelTests {
    @Test("defaults to the current schema version")
    func defaultsToCurrentSchemaVersion() throws {
        let project = try Project(frameRate: RationalTime(num: 24, den: 1))

        #expect(project.schemaVersion == Project.currentSchemaVersion)
        #expect(project.schemaVersion == 2)
        #expect(project.sequences.isEmpty)
    }

    @Test("rejects an unsupported schema version")
    func rejectsUnsupportedSchemaVersion() throws {
        #expect(throws: TimelineModelError.unsupportedSchemaVersion(3)) {
            _ = try Project(
                schemaVersion: 3,
                frameRate: RationalTime(num: 24, den: 1)
            )
        }
    }

    @Test("rejects non-positive project frame rates", arguments: [0, -1])
    func rejectsNonPositiveFrameRate(num: Int64) throws {
        let frameRate = try RationalTime(num: num, den: 1)

        #expect(throws: TimelineModelError.nonPositiveFrameRate) {
            _ = try Project(frameRate: frameRate)
        }
    }

    @Test("rejects duplicate sequence IDs")
    func rejectsDuplicateSequenceIDs() throws {
        let uuid = try #require(UUID(uuidString: "33333333-3333-4333-8333-333333333333"))
        let id = SequenceID(rawValue: uuid)
        let first = try Sequence(id: id, name: "First")
        let second = try Sequence(id: id, name: "Second")

        #expect(throws: TimelineModelError.duplicateSequenceID(id)) {
            _ = try Project(frameRate: RationalTime(num: 24, den: 1), sequences: [first, second])
        }
    }

    @Test("rejects clip IDs duplicated across tracks")
    func rejectsClipIDsDuplicatedAcrossTracks() throws {
        let uuid = try #require(UUID(uuidString: "44444444-4444-4444-8444-444444444444"))
        let id = ClipID(rawValue: uuid)
        let videoClip = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5), id: id)
        let audioClip = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5), id: id)
        let videoTrack = try Track(kind: .video, clips: [videoClip])
        let audioTrack = try Track(kind: .audio, clips: [audioClip])
        let sequence = try Sequence(name: "Sequence", tracks: [videoTrack, audioTrack])

        #expect(throws: TimelineModelError.duplicateClipID(id)) {
            _ = try Project(frameRate: RationalTime(num: 24, den: 1), sequences: [sequence])
        }
    }

    @Test("rejects clip IDs duplicated across sequences")
    func rejectsClipIDsDuplicatedAcrossSequences() throws {
        let uuid = try #require(UUID(uuidString: "55555555-5555-4555-8555-555555555555"))
        let id = ClipID(rawValue: uuid)
        let firstClip = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5), id: id)
        let secondClip = try makeClip(source: makeRange(0, 5), dest: makeRange(0, 5), id: id)
        let firstSequence = try Sequence(name: "First", tracks: [try Track(kind: .video, clips: [firstClip])])
        let secondSequence = try Sequence(name: "Second", tracks: [try Track(kind: .video, clips: [secondClip])])

        #expect(throws: TimelineModelError.duplicateClipID(id)) {
            _ = try Project(
                frameRate: RationalTime(num: 24, den: 1),
                sequences: [firstSequence, secondSequence]
            )
        }
    }

    @Test("inherits the project frame rate")
    func inheritsProjectFrameRate() throws {
        let sequence = try Sequence(name: "Sequence")
        let project = try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: [sequence]
        )

        #expect(project.effectiveFrameRate(for: sequence) == (try RationalTime(num: 24, den: 1)))
    }

    @Test("uses the sequence frame-rate override")
    func usesSequenceOverride() throws {
        let sequence = try Sequence(name: "Sequence", frameRate: RationalTime(num: 30, den: 1))
        let project = try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: [sequence]
        )

        #expect(project.effectiveFrameRate(for: sequence) == (try RationalTime(num: 30, den: 1)))
    }
}
