import Foundation
import Testing
import TimelineCore

@Suite("Nested sequence project validation")
struct NestedSequenceProjectTests {
    private func makeProject(
        sequences: [Sequence]
    ) throws -> Project {
        try Project(
            frameRate: RationalTime(num: 24, den: 1),
            sequences: sequences
        )
    }

    @Test("projects reject references to missing sequences")
    func missingReference() throws {
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try makeNestedClip(
                            sequenceID: SequenceID(),
                            sourceRange: try nestedRange(0, 2),
                            destStart: 0,
                            destEnd: 2
                        )
                    ]
                )
            ]
        )
        #expect(throws: TimelineModelError.sequenceReferenceMissing) {
            _ = try makeProject(sequences: [parent])
        }
    }

    @Test("projects reject cycles")
    func cycle() throws {
        let firstID = SequenceID()
        let secondID = SequenceID()
        let first = try Sequence(
            id: firstID,
            name: "First",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try makeNestedClip(
                            sequenceID: secondID,
                            sourceRange: try nestedRange(0, 2),
                            destStart: 0,
                            destEnd: 2
                        )
                    ]
                )
            ]
        )
        let second = try Sequence(
            id: secondID,
            name: "Second",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try makeNestedClip(
                            sequenceID: firstID,
                            sourceRange: try nestedRange(0, 2),
                            destStart: 0,
                            destEnd: 2
                        )
                    ]
                )
            ]
        )
        #expect(throws: TimelineModelError.nestedSequenceCycle) {
            _ = try makeProject(sequences: [first, second])
        }
    }

    @Test("nested source windows must stay inside the child duration")
    func windowBounds() throws {
        let childID = SequenceID()
        let child = try makeChildSequence(id: childID, duration: 4)
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try makeNestedClip(
                            sequenceID: childID,
                            sourceRange: try nestedRange(1, 6),
                            destStart: 0,
                            destEnd: 5
                        )
                    ]
                )
            ]
        )
        #expect(throws: TimelineModelError.nestedSequenceWindowOutOfRange) {
            _ = try makeProject(sequences: [parent, child])
        }
    }

    @Test("nesting deeper than the limit is rejected")
    func depthLimit() throws {
        let count = Project.maxNestingDepth + 2
        var sequences: [Sequence] = []
        var ids: [SequenceID] = (0..<count).map { _ in SequenceID() }
        for index in 0..<count {
            let childID = index + 1 < count ? ids[index + 1] : nil
            let clips: [Clip]
            if let childID {
                clips = [
                    try makeNestedClip(
                        sequenceID: childID,
                        sourceRange: try nestedRange(0, 1),
                        destStart: 0,
                        destEnd: 1
                    )
                ]
            } else {
                clips = [
                    try Clip(
                        assetID: AssetID(),
                        sourceRange: try nestedRange(0, 1),
                        destRange: try nestedRange(0, 1)
                    )
                ]
            }
            sequences.append(
                try Sequence(
                    id: ids[index],
                    name: "S\(index)",
                    tracks: [try Track(kind: .video, clips: clips)]
                )
            )
        }
        #expect(throws: TimelineModelError.nestedSequenceTooDeep) {
            _ = try makeProject(sequences: sequences)
        }
        ids.removeAll()
    }
}
