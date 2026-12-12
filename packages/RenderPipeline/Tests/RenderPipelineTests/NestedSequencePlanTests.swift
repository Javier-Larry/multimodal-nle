import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import TimelineCore
@testable import RenderPipeline

private func time(_ seconds: Int64) throws -> RationalTime {
    try RationalTime(num: seconds, den: 1)
}

private func span(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: try planTime(start), end: try planTime(end))
}

private func videoClip(
    assetID: AssetID,
    source: TimeRange,
    dest: TimeRange
) throws -> Clip {
    try Clip(assetID: assetID, sourceRange: source, destRange: dest)
}

private func nestedClip(
    childID: SequenceID,
    source: TimeRange,
    dest: TimeRange,
    audioMode: ClipAudioMode = .embedded
) throws -> Clip {
    try Clip(
        assetID: AssetID(),
        sourceKind: .sequence,
        nestedSequenceID: childID,
        sourceRange: source,
        destRange: dest,
        audioMode: audioMode
    )
}

private func project(
    parent: Sequence,
    child: Sequence
) throws -> Project {
    try Project(
        frameRate: RationalTime(num: 10, den: 1),
        sequences: [parent, child]
    )
}

@Suite("Nested sequence composition plan")
struct NestedSequencePlanTests {
    @Test("nested leaves land at the placement offset")
    func placementOffset() throws {
        let assetID = AssetID()
        let childID = SequenceID()
        let child = try Sequence(
            id: childID,
            name: "Child",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: assetID, source: planSpan(0, 4), dest: planSpan(0, 4))]
                )
            ]
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(0, 2),
                            dest: planSpan(1, 3)
                        )
                    ]
                )
            ]
        )
        let plan = try CompositionPlan.make(
            sequence: parent,
            in: try planProject(parent: parent, child: child)
        )

        #expect(plan.videoTracks.count == 1)
        let leaf = try #require(plan.videoTracks.first?.first)
        #expect(leaf.assetID == assetID)
        #expect(leaf.destRange == (try planSpan(1, 3)))
        #expect(leaf.sourceRange == (try planSpan(0, 2)))
        #expect(plan.duration == (try planTime(3)))
    }

    @Test("the source window shifts child content")
    func sourceWindow() throws {
        let assetID = AssetID()
        let childID = SequenceID()
        let child = try Sequence(
            id: childID,
            name: "Child",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: assetID, source: planSpan(0, 4), dest: planSpan(0, 4))]
                )
            ]
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(1, 3),
                            dest: planSpan(2, 4)
                        )
                    ]
                )
            ]
        )
        let plan = try CompositionPlan.make(
            sequence: parent,
            in: try planProject(parent: parent, child: child)
        )
        let leaf = try #require(plan.videoTracks.first?.first)
        #expect(leaf.destRange == (try planSpan(2, 4)))
        #expect(leaf.sourceRange == (try planSpan(1, 3)))
    }

    @Test("child tracks stay stacked above lower parent tracks")
    func zOrder() throws {
        let topAsset = AssetID()
        let bottomAsset = AssetID()
        let otherAsset = AssetID()
        let childID = SequenceID()
        let child = try Sequence(
            id: childID,
            name: "Child",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: topAsset, source: planSpan(0, 2), dest: planSpan(0, 2))]
                ),
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: bottomAsset, source: planSpan(0, 2), dest: planSpan(0, 2))]
                )
            ]
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(0, 2),
                            dest: planSpan(0, 2)
                        )
                    ]
                ),
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: otherAsset, source: planSpan(0, 2), dest: planSpan(0, 2))]
                )
            ]
        )
        let plan = try CompositionPlan.make(
            sequence: parent,
            in: try planProject(parent: parent, child: child)
        )

        #expect(plan.videoTracks.count == 3)
        #expect(plan.videoTracks[0].first?.assetID == topAsset)
        #expect(plan.videoTracks[1].first?.assetID == bottomAsset)
        #expect(plan.videoTracks[2].first?.assetID == otherAsset)
    }

    @Test("muted nested clips drop all child audio")
    func mutedNestedAudio() throws {
        let childID = SequenceID()
        let child = try Sequence(
            id: childID,
            name: "Child",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: AssetID(), source: planSpan(0, 2), dest: planSpan(0, 2))]
                ),
                try Track(
                    kind: .audio,
                    clips: [try planVideoClip(assetID: AssetID(), source: planSpan(0, 2), dest: planSpan(0, 2))]
                )
            ]
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(0, 2),
                            dest: planSpan(0, 2),
                            audioMode: .muted
                        )
                    ]
                )
            ]
        )
        let plan = try CompositionPlan.make(
            sequence: parent,
            in: try planProject(parent: parent, child: child)
        )

        #expect(plan.allAudioTracks.isEmpty)
        #expect(plan.videoTracks.count == 1)
    }

    @Test("child audio is mixed and follows the placement")
    func childAudioOffset() throws {
        let childID = SequenceID()
        let child = try Sequence(
            id: childID,
            name: "Child",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [try planVideoClip(assetID: AssetID(), source: planSpan(0, 2), dest: planSpan(0, 2))]
                ),
                try Track(
                    kind: .audio,
                    clips: [try planVideoClip(assetID: AssetID(), source: planSpan(0, 2), dest: planSpan(0, 2))]
                )
            ]
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(0, 2),
                            dest: planSpan(3, 5)
                        )
                    ]
                )
            ]
        )
        let plan = try CompositionPlan.make(
            sequence: parent,
            in: try planProject(parent: parent, child: child)
        )

        #expect(plan.audioTracks.count == 1)
        #expect(plan.embeddedAudioTracks.count == 1)
        #expect(plan.audioTracks.first?.first?.destRange == (try planSpan(3, 5)))
        #expect(plan.embeddedAudioTracks.first?.first?.destRange == (try planSpan(3, 5)))
    }

    @Test("the single-sequence API refuses unresolved nested clips")
    func unresolvedNestedClip() throws {
        let childID = SequenceID()
        let sequence = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(0, 2),
                            dest: planSpan(0, 2)
                        )
                    ]
                )
            ]
        )
        #expect(throws: RenderPipelineError.missingNestedSequence(childID)) {
            _ = try CompositionPlan.make(sequence: sequence)
        }
    }
}
