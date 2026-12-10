import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Tool engine effects")
struct ToolEngineEffectTests {
    @Test("a transform patch merges fields instead of resetting them")
    func transformPatch() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let result = apply(
            &engine,
            .setClipTransform(
                SetClipTransformArgs(
                    clipID: clipID,
                    transform: TransformPatch(
                        positionX: 0.25,
                        opacity: 0.5
                    )
                )
            )
        )

        #expect(result.isOK)
        #expect(result.timelineVersion == 1)
        let clip = try firstVideoClip(in: engine.project)
        #expect(clip.transform.positionX == 0.25)
        #expect(clip.transform.opacity == 0.5)
        #expect(clip.transform.scale == 1)
        #expect(clip.transform.rotationDegrees == 0)
        #expect(clip.color == .identity)
    }

    @Test("an empty or invalid transform is rejected without a version bump")
    func transformValidation() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)
        let before = engine.project

        let empty = apply(
            &engine,
            .setClipTransform(
                SetClipTransformArgs(clipID: clipID, transform: TransformPatch())
            )
        )
        #expect(!empty.isOK)
        #expect(empty.error?.code == .invalidArgument)

        let badScale = apply(
            &engine,
            .setClipTransform(
                SetClipTransformArgs(
                    clipID: clipID,
                    transform: TransformPatch(scale: 0)
                )
            )
        )
        #expect(!badScale.isOK)
        #expect(badScale.error?.code == .invalidArgument)
        #expect(badScale.timelineVersion == 0)
        #expect(engine.project == before)
    }

    @Test("blend mode is set independently")
    func blendMode() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let result = apply(
            &engine,
            .setClipBlendMode(
                SetClipBlendModeArgs(clipID: clipID, blendMode: .screen)
            )
        )

        #expect(result.isOK)
        #expect(try firstVideoClip(in: engine.project).blendMode == .screen)
    }

    @Test("a transition applies at an adjacent cut and clears with null")
    func transitionLifecycle() throws {
        var engine = ToolEngine(project: try adjacentProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let set = apply(
            &engine,
            .setClipTransition(
                SetClipTransitionArgs(
                    clipID: clipID,
                    transition: TransitionPatch(
                        kind: .crossDissolve,
                        duration: try time(1)
                    )
                )
            )
        )
        #expect(set.isOK, "\(String(describing: set.error))")
        let transition = try #require(
            try firstVideoClip(in: engine.project).transitionOut
        )
        #expect(transition.kind == .crossDissolve)
        #expect(transition.duration == (try time(1)))

        let cleared = apply(
            &engine,
            .setClipTransition(
                SetClipTransitionArgs(clipID: clipID, transition: nil)
            )
        )
        #expect(cleared.isOK)
        #expect(try firstVideoClip(in: engine.project).transitionOut == nil)
    }

    @Test("a transition with no adjacent clip is an invariant failure")
    func transitionNeedsNeighbor() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let result = apply(
            &engine,
            .setClipTransition(
                SetClipTransitionArgs(
                    clipID: clipID,
                    transition: TransitionPatch(
                        kind: .wipe,
                        duration: try time(1)
                    )
                )
            )
        )

        #expect(!result.isOK)
        #expect(result.error?.code == .invariantViolation)
        #expect(result.timelineVersion == 0)
    }

    @Test("speed rewrites the destination duration")
    func speed() throws {
        var engine = ToolEngine(project: try makeProject())
        let clipID = try #require(try videoClipIDs(in: engine.project).first)

        let result = apply(
            &engine,
            .setClipSpeed(
                SetClipSpeedArgs(
                    clipID: clipID,
                    speed: try ClipSpeed(num: 2, den: 1)
                )
            )
        )

        #expect(result.isOK)
        let clip = try firstVideoClip(in: engine.project)
        #expect(clip.speed == (try ClipSpeed(num: 2, den: 1)))
        #expect(clip.destRange == (try range(0, 5)))
        #expect(clip.sourceRange == (try range(100, 110)))
    }
}
