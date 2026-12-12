import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct TimelineDemoDirectManipulationTests {
    @Test("trimming the trailing edge keeps the speed ratio and is undoable")
    func trimTrailing() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        model.selectClip(clip.id)

        model.trimSelectedClip(edge: .trailing, to: 3)

        let trimmed = try #require(model.videoClips.first { $0.id == clip.id })
        #expect(trimmed.destRange.end == (try? RationalTime(num: 3, den: 1)))
        #expect(trimmed.sourceRange.end == (try? RationalTime(num: 103, den: 1)))
        #expect(trimmed.destRange.duration == trimmed.sourceRange.duration)

        model.undo()
        #expect(model.videoClips.first?.destRange.end == (try? RationalTime(num: 4, den: 1)))
    }

    @Test("trimming the leading edge shifts the source in point")
    func trimLeading() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        model.selectClip(clip.id)

        model.trimSelectedClip(edge: .leading, to: 1)

        let trimmed = try #require(model.videoClips.first { $0.id == clip.id })
        #expect(trimmed.destRange.start == (try? RationalTime(num: 1, den: 1)))
        #expect(trimmed.sourceRange.start == (try? RationalTime(num: 101, den: 1)))
        #expect(trimmed.sourceRange.end == (try? RationalTime(num: 104, den: 1)))
    }

    @Test("deleting a clip ripples the track closed")
    func deleteClip() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        model.selectClip(clip.id)

        model.deleteSelectedClip()

        #expect(model.videoClips.count == 2)
        #expect(model.videoClips.first?.destRange.start == (try? RationalTime(num: 2, den: 1)))
        #expect(model.selectedClip == nil)
    }

    @Test("splitting at the playhead uses the selected clip")
    func splitAtPlayhead() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        model.selectClip(clip.id)
        model.setEditTime(2)

        model.splitSelectedClipAtPlayhead()

        #expect(model.videoClips.count == 4)
        #expect(model.videoClips.filter { $0.destRange.start == (try? RationalTime(num: 2, den: 1)) }.count == 1)
    }

    @Test("dropping an asset inserts it at the requested time")
    func insertAsset() throws {
        let model = TimelineDemoModel()
        let assetID = AssetID()
        model.isImportedTimeline = true
        model.assetURLs[assetID] = URL(fileURLWithPath: "/tmp/drop.mov")
        model.assetDurations[assetID] = try RationalTime(num: 2, den: 1)

        model.insertAsset(assetID, at: 2, trackID: model.videoTrackID)

        let inserted = try #require(
            model.videoClips.first { $0.assetID == assetID }
        )
        #expect(inserted.destRange.start == (try? RationalTime(num: 2, den: 1)))
        #expect(inserted.destRange.duration == (try? RationalTime(num: 2, den: 1)))
        #expect(model.canUndo)
    }

    @Test("toolbar focus opens the requested inspector tab")
    func focusInspector() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.videoClips.first)
        model.selectClip(clip.id)

        model.focusInspector(.mask)

        #expect(model.page == .edit)
        #expect(!model.showsAssistant)
        #expect(model.inspectorTab == .mask)
    }

    @Test("onboarding completion is persisted")
    func onboarding() {
        let model = TimelineDemoModel()

        model.completeOnboarding()

        #expect(model.hasSeenOnboarding)
        #expect(OnboardingStore.seen)
    }
}
