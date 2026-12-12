import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct TimelineDemoKeyframeTests {
    @Test("manual keyframes add, update, and remove at the playhead")
    func manualKeyframes() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.selectedClip)
        model.selectClip(clip.id)
        model.setEditTime(1)

        model.addKeyframe(for: .opacity)
        var track = try #require(model.animationTrack(for: .opacity))
        #expect(track.keyframes.count == 1)
        #expect(track.keyframes[0].value == 1)

        model.updateKeyframe(
            for: .opacity,
            index: 0,
            time: try RationalTime(num: 2, den: 1),
            value: 0.4,
            easing: .easeInOut
        )
        track = try #require(model.animationTrack(for: .opacity))
        #expect(track.keyframes[0].time == (try RationalTime(num: 2, den: 1)))
        #expect(track.keyframes[0].value == 0.4)
        #expect(track.keyframes[0].easing == .easeInOut)

        model.undo()
        track = try #require(model.animationTrack(for: .opacity))
        #expect(track.keyframes[0].time == (try RationalTime(num: 1, den: 1)))

        model.removeKeyframe(for: .opacity, at: 0)
        #expect(model.animationTrack(for: .opacity) == nil)
    }

    @Test("multiple properties keep independent tracks")
    func independentTracks() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.selectedClip)
        model.selectClip(clip.id)
        model.setEditTime(1)

        model.addKeyframe(for: .opacity)
        model.addKeyframe(for: .scale)

        #expect(model.animationTrack(for: .opacity)?.keyframes.count == 1)
        #expect(model.animationTrack(for: .scale)?.keyframes.count == 1)
        #expect(model.selectedClip?.animation?.tracks.count == 2)
    }

    @Test("stabilization refuses clips without a real asset")
    func stabilizationGuard() async throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.selectedClip)
        model.selectClip(clip.id)

        await model.stabilizeSelectedClip()

        #expect(model.statusIsError)
        #expect(!model.isAnalyzing)
    }
}
