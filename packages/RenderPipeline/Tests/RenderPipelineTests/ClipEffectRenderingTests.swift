import CoreMedia
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Clip effect rendering")
struct ClipEffectRenderingTests {
    private func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
        try TimeRange(
            start: RationalTime(num: start, den: 1),
            end: RationalTime(num: end, den: 1)
        )
    }

    @Test("all nine clip effects map to frame kernels")
    func mapsKernels() throws {
        let effects = try [
            ClipEffect(kind: .blur, amount: 6),
            ClipEffect(kind: .sharpen, amount: 0.6),
            ClipEffect(kind: .glow, amount: 8, intensity: 1.4),
            ClipEffect(kind: .vignette, amount: 0.35),
            ClipEffect(kind: .grain, amount: 0.15, seed: 7),
            ClipEffect(kind: .pixelate, amount: 9),
            ClipEffect(kind: .halftone, amount: 8, angle: 60),
            ClipEffect(kind: .edgeDetect, amount: 0.5),
            ClipEffect(kind: .chromaticAberration, amount: 3)
        ]
        let mapped = MetalVideoCompositor.frameEffects(effects)
        #expect(mapped.count == 9)
        guard mapped.count == 9 else { return }
        guard case .blur(let radius) = mapped[0] else {
            Issue.record("first kernel should be blur")
            return
        }
        #expect(radius == 6)
        guard case .glow(let glowRadius, let intensity) = mapped[2] else {
            Issue.record("third kernel should be glow")
            return
        }
        #expect(glowRadius == 8)
        #expect(intensity == 1.4)
        guard case .grain(let amount, let seed) = mapped[4] else {
            Issue.record("fifth kernel should be grain")
            return
        }
        #expect(amount == 0.15)
        #expect(seed == 7)
        guard case .pixelate(let blockSize) = mapped[5] else {
            Issue.record("sixth kernel should be pixelate")
            return
        }
        #expect(blockSize == 9)
        guard case .chromaticAberration(let offset) = mapped[8] else {
            Issue.record("last kernel should be chromatic aberration")
            return
        }
        #expect(offset == 3)
    }

    @Test("composition segments keep clip effects")
    func planSegments() throws {
        let effect = try ClipEffect(kind: .vignette, amount: 0.5)
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: range(0, 4),
            destRange: range(0, 4),
            effects: [effect]
        )
        let track = try Track(kind: .video, clips: [clip])
        let plan = CompositionPlan.make(videoTrack: track)
        let segment = try #require(plan.segments.first)
        #expect(segment.effects == [effect])
    }
}
