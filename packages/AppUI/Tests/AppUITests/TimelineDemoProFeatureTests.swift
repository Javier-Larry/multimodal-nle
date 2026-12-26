import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct TimelineDemoProFeatureTests {
    @Test("secondary grade edits are undoable")
    func secondaryUndo() throws {
        let model = TimelineDemoModel()
        let secondary = try ClipSecondaryGrade(
            hueCenter: 0.1,
            hueWidth: 0.1,
            grade: try ClipColorGrade(exposure: 0.5)
        )
        model.setSelectedClipSecondaryGrade(secondary)
        #expect(model.selectedClip?.secondaryGrade == secondary)
        model.undo()
        #expect(model.selectedClip?.secondaryGrade == nil)
    }

    @Test("loudness analysis asks for a clip with media first")
    func loudnessNeedsMedia() async throws {
        let model = TimelineDemoModel()
        await model.analyzeSelectedClipLoudness()
        #expect(model.statusIsError)
        #expect(model.clipLoudness == nil)
    }

    @Test("text tracking refuses non-text selections with a clear message")
    func textTrackingRequiresText() async {
        let model = TimelineDemoModel()
        await model.trackSelectedTextToVideo()
        #expect(model.statusIsError)
        #expect(model.statusMessage.contains("文字"))
    }
}

@MainActor
struct TimelineDemoNewToolTests {
    @Test("loudness normalization asks for media first")
    func normalizeNeedsMedia() async {
        let model = TimelineDemoModel()
        await model.normalizeSelectedClipLoudness()
        #expect(model.statusIsError)
    }

    @Test("silence removal asks for media first")
    func silenceNeedsMedia() async {
        let model = TimelineDemoModel()
        await model.removeSilenceFromSelectedClip()
        #expect(model.statusIsError)
    }

    @Test("mask tracking asks for a real video first")
    func maskTrackingNeedsVideo() async throws {
        let model = TimelineDemoModel()
        let mask = try ClipMask(points: [
            try MaskPoint(x: 0.1, y: 0.1),
            try MaskPoint(x: 0.3, y: 0.1),
            try MaskPoint(x: 0.3, y: 0.3)
        ])
        await model.trackSelectedMask(mask)
        #expect(model.statusIsError)
    }

    @Test("RGB curve edits are undoable and preserve primary color")
    func curveEditsUndo() throws {
        let model = TimelineDemoModel()
        model.setSelectedClipColor(try ClipColorGrade(exposure: 1))
        let curves = try ClipColorCurves(
            master: [
                try ColorCurvePoint(x: 0, y: 0),
                try ColorCurvePoint(x: 1, y: 0.5)
            ]
        )
        model.setSelectedClipColorCurves(curves)
        #expect(model.selectedClip?.color.curves == curves)
        #expect(model.selectedClip?.color.exposure == 1)
        model.undo()
        #expect(model.selectedClip?.color.curves == nil)
        #expect(model.selectedClip?.color.exposure == 1)
    }
}
