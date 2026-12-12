import Foundation
import Testing
import TimelineCore

@Suite("Nested sequence edits")
struct NestedSequenceEditTests {
    private func makeProject(
        sequences: [Sequence]
    ) throws -> Project {
        try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: sequences
        )
    }

    @Test("sequence duration is the furthest clip end")
    func sequenceDuration() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try nestedRange(4, 8),
            destRange: try nestedRange(4, 8)
        )
        let sequence = try Sequence(
            name: "Timed",
            tracks: [try Track(kind: .video, clips: [clip])]
        )
        #expect(sequence.duration == (try RationalTime(num: 8, den: 1)))
    }

    @Test("the root sequence is the first one nothing references")
    func rootSequence() throws {
        let childID = SequenceID()
        let child = try makeChildSequence(id: childID)
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try makeNestedClip(
                            sequenceID: childID,
                            sourceRange: try nestedRange(0, 4),
                            destStart: 0,
                            destEnd: 4
                        )
                    ]
                )
            ]
        )
        let project = try makeProject(sequences: [child, parent])
        #expect(project.rootSequenceID == parent.id)
    }

    @Test("adding an empty sequence keeps existing sequences")
    func addingSequence() throws {
        let project = try Project(frameRate: RationalTime(num: 24, den: 1))
        let sequence = try Sequence(
            name: "New",
            tracks: [try Track(kind: .video)]
        )
        let updated = try project.addingSequence(sequence)

        #expect(updated.sequences.map(\.id) == [sequence.id])
        #expect(project.sequences.isEmpty)
    }

    @Test("inserting a nested clip keeps the reference through split and trim")
    func editOperationsPreserveReference() throws {
        let childID = SequenceID()
        let child = try makeChildSequence(id: childID, duration: 4)
        let parentID = SequenceID()
        let trackID = TrackID()
        let parent = try Sequence(
            id: parentID,
            name: "Parent",
            tracks: [try Track(id: trackID, kind: .video)]
        )
        var project = try makeProject(sequences: [parent, child])

        project = try project.insertingClip(
            assetID: AssetID(),
            sourceRange: try nestedRange(0, 4),
            at: .zero,
            in: parentID,
            track: trackID,
            sourceKind: .sequence,
            nestedSequenceID: childID
        )
        let clip = try #require(project.sequences[0].tracks[0].clips.first)
        #expect(clip.nestedSequenceID == childID)

        project = try project.splittingClip(clip.id, at: try RationalTime(num: 2, den: 1))
        let split = project.sequences[0].tracks[0].clips
        #expect(split.count == 2)
        #expect(split.allSatisfy { $0.nestedSequenceID == childID })

        let rightID = try #require(split.last?.id)
        project = try project.trimmingClip(
            rightID,
            sourceRange: try nestedRange(2, 3),
            destRange: try nestedRange(2, 3)
        )
        let trimmed = try #require(project.sequences[0].tracks[0].clips.last)
        #expect(trimmed.nestedSequenceID == childID)
        #expect(trimmed.sourceRange == (try nestedRange(2, 3)))
    }
}
