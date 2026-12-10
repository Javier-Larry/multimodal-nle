import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct TimelineDemoLookTests {
    @Test("color edits are undoable")
    func colorUndo() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.selectedClip)

        model.setSelectedClipColor(try ClipColorGrade(exposure: 1, saturation: 1.4))
        #expect(model.selectedClip?.color.exposure == 1)
        #expect(model.selectedClip?.color.saturation == 1.4)

        model.undo()
        #expect(model.selectedClip?.color == clip.color)
    }

    @Test("transform and blend mode edit independently")
    func transformAndBlend() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.selectedClip)

        var transform = clip.transform
        transform.scale = 1.5
        transform.rotationDegrees = 12
        model.setSelectedClipTransform(transform)
        model.setSelectedClipBlendMode(.screen)

        #expect(model.selectedClip?.transform.scale == 1.5)
        #expect(model.selectedClip?.transform.rotationDegrees == 12)
        #expect(model.selectedClip?.blendMode == .screen)

        model.undo()
        #expect(model.selectedClip?.blendMode == .normal)
        #expect(model.selectedClip?.transform.scale == 1.5)
        model.undo()
        #expect(model.selectedClip?.transform.scale == 1)
    }

    @Test("LUT and chroma key can be set and cleared")
    func lutAndKey() throws {
        let model = TimelineDemoModel()

        model.setSelectedClipLUT(
            try ClipLUT(path: "/tmp/look.cube", gridSize: 17, strength: 0.5)
        )
        model.setSelectedClipChromaKey(
            try ClipChromaKey(keyColor: .green, tolerance: 0.3)
        )
        #expect(model.selectedClip?.lut?.gridSize == 17)
        #expect(model.selectedClip?.chromaKey?.tolerance == 0.3)

        model.setSelectedClipLUT(nil)
        model.setSelectedClipChromaKey(nil)
        #expect(model.selectedClip?.lut == nil)
        #expect(model.selectedClip?.chromaKey == nil)
    }

    @Test("masks replace as a set")
    func masks() throws {
        let model = TimelineDemoModel()
        let mask = try ClipMask(
            points: [
                try MaskPoint(x: 0.1, y: 0.1),
                try MaskPoint(x: 0.9, y: 0.1),
                try MaskPoint(x: 0.5, y: 0.9)
            ],
            feather: 0.03
        )

        model.setSelectedClipMasks([mask])
        #expect(model.selectedClip?.masks.count == 1)
        #expect(model.selectedClip?.masks.first?.feather == 0.03)

        model.undo()
        #expect(model.selectedClip?.masks.isEmpty == true)
    }

    @Test("transition needs an adjacent next clip")
    func transitionNeedsNeighbor() throws {
        let model = TimelineDemoModel()
        #expect(!model.canApplyTransition)

        model.setSelectedClipTransition(
            try Transition(kind: .wipe, duration: try RationalTime(num: 1, den: 2))
        )
        #expect(model.statusIsError)
        #expect(model.selectedClip?.transitionOut == nil)

        let first = try Clip(
            assetID: AssetID(),
            sourceRange: try range(0, 4),
            destRange: try range(0, 4)
        )
        let second = try Clip(
            assetID: AssetID(),
            sourceRange: try range(4, 8),
            destRange: try range(4, 8)
        )
        let track = try Track(
            id: model.videoTrackID,
            kind: .video,
            clips: [first, second]
        )
        let sequence = try Sequence(
            id: model.sequenceID,
            name: "Adjacent",
            tracks: [track]
        )
        model.project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        model.selectClip(first.id)

        #expect(model.canApplyTransition)
        model.setSelectedClipTransition(
            try Transition(kind: .wipe, duration: try RationalTime(num: 1, den: 2))
        )
        #expect(model.selectedClip?.transitionOut?.kind == .wipe)
    }

    @Test("exporting without media reports an error instead of writing a file")
    func exportGuard() async throws {
        let model = TimelineDemoModel()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-ui-export-\(UUID().uuidString).mp4")

        await model.exportMovie(to: url)

        #expect(model.statusIsError)
        #expect(!model.isExporting)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("playback needs imported media")
    func playbackGuard() {
        let model = TimelineDemoModel()

        model.togglePlayback()

        #expect(model.statusIsError)
        #expect(!model.isPlaying)
    }

    private func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
        try TimeRange(
            start: RationalTime(num: start, den: 1),
            end: RationalTime(num: end, den: 1)
        )
    }
}
