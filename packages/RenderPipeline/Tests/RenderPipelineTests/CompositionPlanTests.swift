import CoreMedia
import Testing
import TimelineCore
@testable import RenderPipeline

struct CompositionPlanTests {
    @Test("maps clips to ordered segments and keeps gaps")
    func mapsClipsToSegments() throws {
        let track = try Track(
            kind: .video,
            clips: [
                clip(source: range(10, 14), dest: range(0, 4)),
                clip(source: range(50, 56), dest: range(12, 18))
            ]
        )

        let plan = CompositionPlan.make(videoTrack: track)

        #expect(plan.segments.count == 2)
        #expect(plan.segments[0].destRange == range(0, 4))
        #expect(plan.segments[1].destRange == range(12, 18))
        #expect(plan.segments[1].sourceRange == range(50, 56))
        #expect(plan.duration == range(12, 18).end)
    }

    @Test("an empty track produces an empty plan")
    func emptyTrack() throws {
        let plan = CompositionPlan.make(videoTrack: try Track(kind: .video))

        #expect(plan.segments.isEmpty)
        #expect(plan.duration == .zero)
    }

    @Test("rational seconds convert to exact CMTime")
    func convertsRationalTime() throws {
        let half = try RationalTime(num: 5, den: 2)
        let cmTime = MediaTime.cmTime(half)

        #expect(cmTime.value == 5)
        #expect(cmTime.timescale == 2)
        #expect(CMTimeGetSeconds(cmTime) == 2.5)
    }

    @Test("time ranges keep their duration at the boundary")
    func convertsTimeRange() {
        let cmRange = MediaTime.cmTimeRange(range(2, 5))

        #expect(CMTimeGetSeconds(cmRange.start) == 2)
        #expect(CMTimeGetSeconds(cmRange.duration) == 3)
    }

    private func range(_ start: Int64, _ end: Int64) -> TimeRange {
        do {
            return try TimeRange(
                start: RationalTime(num: start, den: 1),
                end: RationalTime(num: end, den: 1)
            )
        } catch {
            preconditionFailure("Invalid fixture range: \(error)")
        }
    }

    private func clip(source: TimeRange, dest: TimeRange) -> Clip {
        do {
            return try Clip(assetID: AssetID(), sourceRange: source, destRange: dest)
        } catch {
            preconditionFailure("Invalid fixture clip: \(error)")
        }
    }
}
