import AppUI
import Testing
import TimelineCore

@MainActor
struct TimelineDemoSequenceTests {
    private func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
        try TimeRange(
            start: try RationalTime(num: start, den: 1),
            end: try RationalTime(num: end, den: 1)
        )
    }

    private struct Harness {
        let model: TimelineDemoModel
        let rootID: SequenceID
        let childID: SequenceID
        let trackID: TrackID
    }

    /// Builds a parent/child pair through the public model API: create a
    /// sequence, put one synthetic clip in it, then return to the parent.
    private func installedModel() throws -> Harness {
        let model = TimelineDemoModel()
        let rootID = model.sequenceID
        let childID = try #require(model.createSequence())
        model.setEditTime(0)
        model.operation = .insert
        model.apply()
        #expect(model.videoClips.count == 1)
        #expect(model.returnToParentSequence())
        let trackID = try #require(model.videoTracks.first?.id)
        return Harness(
            model: model,
            rootID: rootID,
            childID: childID,
            trackID: trackID
        )
    }

    @Test("new sequences open directly and return to the parent")
    func createSequenceNavigates() throws {
        let model = TimelineDemoModel()
        let parentID = model.sequenceID

        let newID = try #require(model.createSequence())
        #expect(model.sequenceID == newID)
        #expect(model.isInsideNestedSequence)
        #expect(model.navigationPath.map(\.id) == [parentID, newID])
        #expect(model.sequenceInfos.count == 2)

        #expect(model.returnToParentSequence())
        #expect(model.sequenceID == parentID)
        #expect(!model.isInsideNestedSequence)
    }

    @Test("undoing a new sequence does not leave the editor on a missing timeline")
    func undoNewSequence() throws {
        let model = TimelineDemoModel()
        let parentID = model.sequenceID

        _ = try #require(model.createSequence())
        model.undo()

        #expect(model.sequenceID == parentID)
        #expect(model.project.sequences.contains { $0.id == model.sequenceID })
        #expect(!model.isInsideNestedSequence)
    }

    @Test("inserting a child sequence creates a nested clip")
    func insertNestedSequence() throws {
        let harness = try installedModel()
        let model = harness.model
        let rootID = harness.rootID
        let childID = harness.childID
        let trackID = harness.trackID

        model.setEditTime(1)
        model.insertNestedSequenceAtPlayhead(childID)

        let clip = try #require(model.allClips.first { $0.sourceKind == .sequence })
        #expect(clip.sourceKind == .sequence)
        #expect(clip.nestedSequenceID == childID)
        #expect(clip.destRange == (try range(1, 3)))
        #expect(clip.sourceRange == (try range(0, 2)))
        #expect(model.selectedClipID == clip.id)
        #expect(model.statusIsError == false)
        #expect(model.sequenceID == rootID)

        let info = try #require(model.sequenceInfos.first { $0.id == childID })
        #expect(info.isReferenced)
    }

    @Test("a sequence cannot be nested into itself")
    func rejectsSelfNesting() throws {
        let harness = try installedModel()
        let model = harness.model
        let trackID = harness.trackID

        model.insertNestedSequence(model.sequenceID, at: 0, trackID: trackID)

        #expect(model.allClips.allSatisfy { $0.sourceKind != .sequence })
        #expect(model.statusIsError)
    }

    @Test("double-clicking a nested clip dives in and back out")
    func openNestedClip() throws {
        let harness = try installedModel()
        let model = harness.model
        let rootID = harness.rootID
        let childID = harness.childID
        model.insertNestedSequence(childID, at: 0, trackID: model.videoTracks[0].id)
        let nestedID = try #require(model.selectedClipID)

        model.openNestedClip(nestedID)

        #expect(model.sequenceID == childID)
        #expect(model.videoClips.count == 1)
        #expect(model.videoClips.first?.sourceKind == .video)

        #expect(model.returnToParentSequence())
        #expect(model.sequenceID == rootID)
        #expect(model.selectedClipID == nestedID)
    }

    @Test("nested clip trims stop at the child sequence bounds")
    func trimNestedWindow() throws {
        let harness = try installedModel()
        let model = harness.model
        let childID = harness.childID
        let trackID = harness.trackID
        model.insertNestedSequence(childID, at: 1, trackID: trackID)
        let clipID = try #require(model.selectedClipID)

        model.trimSelectedClip(edge: .trailing, to: 10)
        let afterTail = try #require(model.allClips.first { $0.id == clipID })
        #expect(afterTail.destRange == (try range(1, 3)))
        #expect(afterTail.sourceRange == (try range(0, 2)))

        model.trimSelectedClip(edge: .leading, to: 0.2)
        let afterHead = try #require(model.allClips.first { $0.id == clipID })
        #expect(afterHead.destRange == (try range(1, 3)))
        #expect(afterHead.sourceRange == (try range(0, 2)))
    }

    @Test("nested clips cannot start a transition")
    func nestedTransitionDisabled() throws {
        let harness = try installedModel()
        let model = harness.model
        let childID = harness.childID
        let trackID = harness.trackID
        model.insertNestedSequence(childID, at: 0, trackID: trackID)

        #expect(model.canApplyTransition == false)
    }
}
