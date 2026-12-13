import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("Speed ramp")
@MainActor
struct SpeedRampTests {
    @Test("planner preserves both windows and ramps speeds")
    func planner() throws {
        let source = try TimeRange(
            start: .zero,
            end: RationalTime(num: 6, den: 1)
        )
        let destination = try TimeRange(
            start: try RationalTime(num: 2, den: 1),
            end: try RationalTime(num: 5, den: 1)
        )
        let pieces = SpeedRampPlanner.pieces(
            source: source,
            destination: destination,
            startMultiplier: 0.5,
            endMultiplier: 2
        )
        #expect(pieces.count == 8)
        #expect(pieces.first?.sourceRange.start == source.start)
        #expect(pieces.last?.sourceRange.end == source.end)
        #expect(pieces.first?.destRange.start == destination.start)
        #expect(pieces.last?.destRange.end == destination.end)
        for pair in zip(pieces, pieces.dropFirst()) {
            #expect(pair.0.destRange.end == pair.1.destRange.start)
            #expect(pair.0.sourceRange.end == pair.1.sourceRange.start)
        }
        let firstSpeed = try #require(pieces.first?.speed)
        let lastSpeed = try #require(pieces.last?.speed)
        let first = Double(firstSpeed.num) / Double(firstSpeed.den)
        let last = Double(lastSpeed.num) / Double(lastSpeed.den)
        #expect(first < last)
    }

    @Test("an arbitrary multiplier curve compiles into adjacent pieces")
    func curve() throws {
        let source = try TimeRange(
            start: .zero,
            end: RationalTime(num: 6, den: 1)
        )
        let destination = try TimeRange(
            start: .zero,
            end: RationalTime(num: 3, den: 1)
        )
        let pieces = SpeedRampPlanner.pieces(
            source: source,
            destination: destination,
            multipliers: [0.5, 0.5, 2, 2]
        )
        #expect(pieces.count == 4)
        #expect(pieces.first?.sourceRange.start == source.start)
        #expect(pieces.last?.sourceRange.end == source.end)
        #expect(pieces.last?.destRange.end == destination.end)
        let firstSpeed = try #require(pieces.first?.speed)
        let lastSpeed = try #require(pieces.last?.speed)
        #expect(
            Double(firstSpeed.num) / Double(firstSpeed.den)
                < Double(lastSpeed.num) / Double(lastSpeed.den)
        )
    }

    @Test("applying a ramp keeps duration and is undoable")
    func apply() throws {
        let model = TimelineDemoModel()
        let assetID = AssetID()
        model.assetURLs[assetID] = URL(fileURLWithPath: "/tmp/ramp.mov")
        model.assetKinds[assetID] = .video
        model.assetDurations[assetID] = try RationalTime(num: 4, den: 1)
        let range = try TimeRange(
            start: .zero,
            end: RationalTime(num: 4, den: 1)
        )
        let clip = try Clip(
            assetID: assetID,
            sourceRange: range,
            destRange: range
        )
        let track = try Track(
            kind: .video,
            name: "V1",
            clips: [clip]
        )
        let sequence = try Sequence(
            id: model.sequenceID,
            name: "速度渐变",
            tracks: [track]
        )
        model.project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        model.selectClip(clip.id)

        model.applySpeedRamp(startMultiplier: 0.5, endMultiplier: 2)

        let clips = try #require(model.currentSequence?.tracks.first?.clips)
        #expect(clips.count == 8)
        #expect(model.currentSequence?.duration == range.duration)
        #expect(clips.first?.speed != clips.last?.speed)
        #expect(clips.allSatisfy { $0.sourceRange.duration > .zero })

        model.undo()
        #expect(model.currentSequence?.tracks.first?.clips.count == 1)
    }
}
