import AppUI
import Testing
import TimelineCore

@MainActor
struct TimelineDemoModelTests {
    @Test("loads the sample project and selects the first video clip")
    func loadsSampleProject() {
        let model = TimelineDemoModel()

        #expect(model.videoClips.count == 3)
        #expect(model.audioClips.count == 2)
        #expect(model.selectedClipID == model.videoClips.first?.id)
        #expect(model.statusIsError == false)
    }

    @Test("insert splits the clip under the edit point and shifts later clips")
    func insertSplitsAndShifts() throws {
        let model = TimelineDemoModel()
        let originalFirstID = try #require(model.videoClips.first?.id)
        let audioBefore = model.audioClips
        model.setEditTime(2)
        model.operation = .insert

        model.apply()

        let clips = model.videoClips
        #expect(clips.count == 5)
        #expect(clips[0].id == originalFirstID)
        #expect(clips[0].destRange == range(0, 2))
        #expect(clips[1].destRange == range(2, 4))
        #expect(clips[2].destRange == range(4, 6))
        #expect(clips[2].id != originalFirstID)
        #expect(clips[3].destRange == range(8, 12))
        #expect(clips[4].destRange == range(15, 20))
        #expect(model.audioClips == audioBefore)
        #expect(model.statusIsError == false)
        #expect(model.selectedClipID == clips[1].id)
    }

    @Test("insert uses the exact half-second edit point")
    func insertAtHalfSecond() throws {
        let model = TimelineDemoModel()
        model.setEditTime(2.5)
        model.operation = .insert
        let expectedRange = range(5, 9, den: 2)

        model.apply()

        let inserted = try #require(model.videoClips.first { $0.destRange == expectedRange })
        #expect(model.videoClips.count == 5)
        #expect(inserted.destRange.duration == expectedRange.duration)
    }

    @Test("overwrite trims overlapping clips and leaves later clips in place")
    func overwriteTrimsWithoutShifting() throws {
        let model = TimelineDemoModel()
        let originalFirstID = try #require(model.videoClips.first?.id)
        model.setEditTime(2)
        model.operation = .overwrite

        model.apply()

        let clips = model.videoClips
        #expect(clips.count == 4)
        #expect(clips[0].id == originalFirstID)
        #expect(clips[0].destRange == range(0, 2))
        #expect(clips[1].destRange == range(2, 4))
        #expect(clips[2].destRange == range(6, 10))
        #expect(clips[3].destRange == range(13, 18))
        #expect(model.selectedClipID == clips[1].id)
    }

    @Test("overwrite at zero trims the clip and keeps the remainder")
    func overwriteAtZeroTrimsClip() {
        let model = TimelineDemoModel()
        model.setEditTime(0)
        model.operation = .overwrite

        model.apply()

        let clips = model.videoClips
        #expect(clips.count == 4)
        #expect(clips[0].destRange == range(0, 2))
        #expect(clips[1].destRange == range(2, 4))
        #expect(clips[2].destRange == range(6, 10))
    }

    @Test("ripple delete closes the gap and moves later clips left")
    func rippleDeleteClosesGap() {
        let model = TimelineDemoModel()
        model.setEditTime(2)
        model.operation = .ripple

        model.apply()

        let clips = model.videoClips
        #expect(clips.count == 3)
        #expect(clips[0].destRange == range(0, 2))
        #expect(clips[1].destRange == range(4, 8))
        #expect(clips[2].destRange == range(11, 16))
    }

    @Test("trim shortens the selected clip and keeps its ID")
    func trimShortensSelectedClip() throws {
        let model = TimelineDemoModel()
        let selectedID = try #require(model.selectedClipID)
        model.operation = .trim

        model.apply()

        let clip = try #require(model.videoClips.first)
        #expect(clip.id == selectedID)
        #expect(clip.destRange == range(0, 3))
        #expect(model.statusIsError == false)
    }

    @Test("trim refuses to shorten a clip below one second")
    func trimStopsAtMinimum() {
        let model = TimelineDemoModel()
        model.operation = .trim

        for _ in 0..<3 {
            model.apply()
        }
        #expect(model.videoClips[0].destRange == range(0, 1))
        #expect(model.statusIsError == false)

        model.apply()

        #expect(model.statusIsError == true)
        #expect(model.videoClips[0].destRange == range(0, 1))
    }

    @Test("edit time is clamped to the visible range")
    func editTimeIsClamped() {
        let model = TimelineDemoModel()

        model.setEditTime(-4)
        #expect(model.editTime == 0)

        model.setEditTime(999)
        #expect(model.editTime == model.maxEditTime)
    }

    @Test("selecting an unknown clip keeps the current selection")
    func unknownSelectionIsIgnored() {
        let model = TimelineDemoModel()
        let original = model.selectedClipID

        model.selectClip(ClipID())

        #expect(model.selectedClipID == original)
    }

    @Test("reset restores the sample project")
    func resetRestoresSample() {
        let model = TimelineDemoModel()
        model.setEditTime(2)
        model.operation = .insert
        model.apply()

        model.reset()

        #expect(model.videoClips.count == 3)
        #expect(model.audioClips.count == 2)
        #expect(model.editTime == 2)
        #expect(model.operation == .insert)
        #expect(model.statusIsError == false)
        #expect(model.canUndo == false)
        #expect(model.canRedo == false)
    }

    @Test("undo and redo walk the edit history")
    func undoRedoWalkHistory() throws {
        let model = TimelineDemoModel()
        let originalFirstID = try #require(model.videoClips.first?.id)
        model.setEditTime(2)
        model.operation = .insert

        model.apply()
        #expect(model.videoClips.count == 5)
        #expect(model.canUndo)
        #expect(!model.canRedo)

        model.undo()
        #expect(model.videoClips.count == 3)
        #expect(model.videoClips.first?.id == originalFirstID)
        #expect(!model.canUndo)
        #expect(model.canRedo)

        model.redo()
        #expect(model.videoClips.count == 5)
        #expect(model.canUndo)
        #expect(!model.canRedo)
    }

    @Test("a failed edit does not create an undo entry")
    func failedEditSkipsHistory() {
        let model = TimelineDemoModel()
        model.operation = .trim
        for _ in 0..<3 {
            model.apply()
        }
        #expect(model.canUndo)

        model.apply()
        #expect(model.statusIsError)
        #expect(model.canUndo)

        model.undo()
        #expect(model.videoClips[0].destRange == range(0, 2))
    }

    @Test("a new edit clears the redo stack")
    func newEditClearsRedo() {
        let model = TimelineDemoModel()
        model.setEditTime(2)
        model.operation = .insert
        model.apply()
        model.undo()
        #expect(model.canRedo)

        model.operation = .ripple
        model.apply()
        #expect(!model.canRedo)
    }

    private func range(_ start: Int64, _ end: Int64, den: Int64 = 1) -> TimeRange {
        do {
            return try TimeRange(
                start: RationalTime(num: start, den: den),
                end: RationalTime(num: end, den: den)
            )
        } catch {
            preconditionFailure("Invalid test fixture range: \(error)")
        }
    }
}
