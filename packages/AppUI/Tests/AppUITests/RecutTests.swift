import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("Segment recut")
@MainActor
struct RecutTests {
    @Test("re-cutting a B-roll segment swaps the shot and is undoable")
    func recut() throws {
        let model = TimelineDemoModel()
        let first = AssetID()
        let second = AssetID()
        let duration = try RationalTime(num: 6, den: 1)
        model.assetURLs[first] = URL(fileURLWithPath: "/tmp/a.mov")
        model.assetURLs[second] = URL(fileURLWithPath: "/tmp/b.mov")
        model.assetKinds[first] = .video
        model.assetKinds[second] = .video
        model.assetDurations[first] = duration
        model.assetDurations[second] = duration

        let range = try TimeRange(
            start: .zero,
            end: try RationalTime(num: 2, den: 1)
        )
        let clip = try Clip(
            assetID: first,
            sourceRange: range,
            destRange: range
        )
        let track = try Track(
            kind: .video,
            name: "V2 · B-roll",
            clips: [clip]
        )
        let sequence = try Sequence(
            id: model.sequenceID,
            name: "重剪测试",
            tracks: [track]
        )
        model.project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        model.selectClip(clip.id)
        #expect(model.canRecutSelectedSegment)

        #expect(model.recutSelectedSegment())
        let swapped = try #require(model.selectedClip)
        #expect(swapped.id == clip.id)
        #expect(swapped.assetID == second)
        #expect(swapped.destRange == clip.destRange)

        model.undo()
        #expect(model.selectedClip?.assetID == first)
    }

    @Test("narration and text clips are protected from recut")
    func protectedClips() throws {
        let model = TimelineDemoModel()
        let range = try TimeRange(
            start: .zero,
            end: try RationalTime(num: 2, den: 1)
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: range,
            destRange: range
        )
        let track = try Track(
            kind: .video,
            name: "V1 · 口播",
            clips: [clip]
        )
        let sequence = try Sequence(
            id: model.sequenceID,
            name: "口播",
            tracks: [track]
        )
        model.project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        model.selectClip(clip.id)
        #expect(!model.canRecutSelectedSegment)
        #expect(!model.recutSelectedSegment())
    }
}
