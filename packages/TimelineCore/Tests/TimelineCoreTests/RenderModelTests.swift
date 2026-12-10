import Foundation
import Testing
@testable import TimelineCore

private func renderRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func renderTransition(
    _ kind: TransitionKind = .crossDissolve,
    duration: Int64 = 2
) throws -> Transition {
    try Transition(
        kind: kind,
        duration: RationalTime(num: duration, den: 1)
    )
}

private func makeRenderProject() throws -> Project {
    let first = try Clip(
        assetID: AssetID(),
        sourceRange: renderRange(0, 10),
        destRange: renderRange(0, 10),
        transform: ClipTransform(scale: 0.5, opacity: 0.8),
        blendMode: .screen,
        transitionOut: try renderTransition()
    )
    let second = try Clip(
        assetID: AssetID(),
        sourceRange: renderRange(100, 110),
        destRange: renderRange(10, 20)
    )
    let track = try Track(kind: .video, clips: [first, second])
    let sequence = try Sequence(name: "Render", tracks: [track])
    return try Project(frameRate: RationalTime(num: 30, den: 1), sequences: [sequence])
}

@Suite("Render model")
struct RenderModelTests {
    @Test("clips default to an identity transform and normal blend")
    func defaults() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(0, 4),
            destRange: renderRange(0, 4)
        )

        #expect(clip.transform == .identity)
        #expect(clip.blendMode == .normal)
        #expect(clip.transitionOut == nil)

        let data = try JSONEncoder().encode(clip)
        let object = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(object["transform"] == nil)
        #expect(object["blendMode"] == nil)
        #expect(object["transitionOut"] == nil)
    }

    @Test("a non-default transform, blend, and transition round-trip")
    func roundTripsRenderFields() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(0, 10),
            destRange: renderRange(0, 10),
            transform: ClipTransform(
                positionX: 0.25,
                positionY: -0.1,
                scale: 0.5,
                rotationDegrees: 15,
                opacity: 0.8
            ),
            blendMode: .multiply,
            transitionOut: try renderTransition(.wipe, duration: 3)
        )

        let decoded = try JSONDecoder().decode(
            Clip.self,
            from: JSONEncoder().encode(clip)
        )

        #expect(decoded == clip)
    }

    @Test("invalid transforms are rejected")
    func rejectsInvalidTransforms() {
        #expect(throws: TimelineModelError.invalidTransform) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: renderRange(0, 4),
                destRange: renderRange(0, 4),
                transform: ClipTransform(scale: 0)
            )
        }
        #expect(throws: TimelineModelError.invalidTransform) {
            _ = try Clip(
                assetID: AssetID(),
                sourceRange: renderRange(0, 4),
                destRange: renderRange(0, 4),
                transform: ClipTransform(opacity: 1.5)
            )
        }
    }

    @Test("a transition needs an adjacent next video clip")
    func transitionNeedsAdjacentNextClip() throws {
        let lonely = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(0, 10),
            destRange: renderRange(0, 10),
            transitionOut: try renderTransition()
        )
        #expect(throws: TimelineModelError.invalidTransition) {
            _ = try Track(kind: .video, clips: [lonely])
        }

        let gap = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(0, 10),
            destRange: renderRange(0, 10),
            transitionOut: try renderTransition()
        )
        let afterGap = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(100, 110),
            destRange: renderRange(12, 22)
        )
        #expect(throws: TimelineModelError.invalidTransition) {
            _ = try Track(kind: .video, clips: [gap, afterGap])
        }

        let audioClip = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(0, 10),
            destRange: renderRange(0, 10),
            transitionOut: try renderTransition()
        )
        let audioNext = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(100, 110),
            destRange: renderRange(10, 20)
        )
        #expect(throws: TimelineModelError.invalidTransition) {
            _ = try Track(kind: .audio, clips: [audioClip, audioNext])
        }
    }

    @Test("a transition cannot be longer than either clip")
    func transitionDurationIsBounded() throws {
        let first = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(0, 3),
            destRange: renderRange(0, 3),
            transitionOut: try renderTransition(duration: 4)
        )
        let second = try Clip(
            assetID: AssetID(),
            sourceRange: renderRange(100, 110),
            destRange: renderRange(3, 13)
        )

        #expect(throws: TimelineModelError.invalidTransition) {
            _ = try Track(kind: .video, clips: [first, second])
        }
    }

    @Test("split keeps the transform and moves the transition to the right half")
    func splitPreservesRenderFields() throws {
        let project = try makeRenderProject()
        let first = try #require(project.sequences.first?.tracks.first?.clips.first)

        let updated = try project.splittingClip(first.id, at: RationalTime(num: 4, den: 1))
        let clips = try #require(updated.sequences.first?.tracks.first?.clips)

        #expect(clips.count == 3)
        #expect(clips[0].transform == first.transform)
        #expect(clips[0].blendMode == .screen)
        #expect(clips[0].transitionOut == nil)
        #expect(clips[1].transform == first.transform)
        #expect(clips[1].transitionOut == first.transitionOut)
    }

    @Test("slip keeps the transform, blend, and transition")
    func slipPreservesRenderFields() throws {
        let project = try makeRenderProject()
        let first = try #require(project.sequences.first?.tracks.first?.clips.first)

        let updated = try project.slippingClip(
            first.id,
            by: RationalTime(num: 1, den: 1)
        )
        let clip = try #require(updated.sequences.first?.tracks.first?.clips.first)

        #expect(clip.transform == first.transform)
        #expect(clip.blendMode == .screen)
        #expect(clip.transitionOut == first.transitionOut)
    }

    @Test("trimming away from the cut rejects the broken transition")
    func trimRejectsBrokenTransition() throws {
        let project = try makeRenderProject()
        let first = try #require(project.sequences.first?.tracks.first?.clips.first)

        #expect(throws: TimelineEditError.invalidClip(.invalidTransition)) {
            _ = try project.trimmingClip(
                first.id,
                sourceRange: renderRange(0, 8),
                destRange: renderRange(0, 8)
            )
        }
    }
}
