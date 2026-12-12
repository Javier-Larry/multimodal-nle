import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Edit plan compiler")
struct EditPlanCompilerTests {
    @Test("a compiled plan keeps every invariant")
    func compilesValidProject() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )
        let plan = try #require(
            try BeatMontagePlanner().candidates(
                brief: brief,
                beats: beats,
                catalog: fixture.catalog
            ).first
        )

        let compiled = try EditPlanCompiler.compile(
            plan: plan,
            catalog: fixture.catalog,
            frameRate: AutoEditFixtures.frameRate
        )

        #expect(compiled.project.sequences.count == 1)
        #expect(compiled.sequence.duration == plan.targetDuration)
        #expect(compiled.sequence.tracks.count == 2)
        #expect(compiled.sequence.markers.count == plan.shots.count - 1)

        let video = try #require(
            compiled.sequence.tracks.first { $0.kind == .video }
        )
        #expect(video.clips.count == plan.shots.count)
        #expect(video.clips.allSatisfy { $0.audioMode == .muted })
        #expect(video.clips.first?.destRange.start == .zero)
        for (clip, shot) in zip(video.clips, plan.shots) {
            #expect(clip.assetID == shot.assetID)
            #expect(clip.sourceRange.start == shot.sourceIn)
            #expect(clip.destRange.duration == shot.duration)
        }

        let audio = try #require(
            compiled.sequence.tracks.first { $0.kind == .audio }
        )
        let musicClip = try #require(audio.clips.first)
        let expectedRange = try TimeRange(start: .zero, end: plan.targetDuration)
        #expect(musicClip.assetID == fixture.musicID)
        #expect(musicClip.destRange == expectedRange)
        #expect(compiled.assets.count == fixture.catalog.assets.count)
    }

    @Test("a source point outside the asset is rejected")
    func rejectsOutOfRangeSource() throws {
        let fixture = try AutoEditFixtures.catalog()
        guard let fiveSeconds = EditTime.time(seconds: 5),
              let oneSecond = EditTime.time(seconds: 1),
              let target = EditTime.time(seconds: 1) else {
            return
        }
        let plan = try EditPlan(
            name: "bad",
            targetDuration: target,
            shots: [
                EditPlanShot(
                    assetID: fixture.visualIDs[0],
                    sourceIn: fiveSeconds,
                    duration: oneSecond
                )
            ],
            music: nil,
            seed: 1
        )

        #expect(throws: EditPlanError.self) {
            _ = try EditPlanCompiler.compile(
                plan: plan,
                catalog: fixture.catalog,
                frameRate: AutoEditFixtures.frameRate
            )
        }
    }

    @Test("plan sums must equal the target duration")
    func rejectsDurationMismatch() throws {
        let fixture = try AutoEditFixtures.catalog()
        guard let oneSecond = EditTime.time(seconds: 1),
              let twoSeconds = EditTime.time(seconds: 2) else {
            return
        }
        #expect(throws: EditPlanError.durationMismatch) {
            _ = try EditPlan(
                name: "bad",
                targetDuration: twoSeconds,
                shots: [
                    EditPlanShot(
                        assetID: fixture.visualIDs[0],
                        sourceIn: .zero,
                        duration: oneSecond
                    )
                ],
                music: nil,
                seed: 1
            )
        }
    }

    @Test("cut times are the cumulative ends before the final shot")
    func cutTimes() throws {
        let fixture = try AutoEditFixtures.catalog()
        guard let oneSecond = EditTime.time(seconds: 1) else { return }
        let plan = try EditPlan(
            name: "cuts",
            targetDuration: oneSecond,
            shots: [
                EditPlanShot(
                    assetID: fixture.visualIDs[0],
                    sourceIn: .zero,
                    duration: try RationalTime(num: 1, den: 4)
                ),
                EditPlanShot(
                    assetID: fixture.visualIDs[1],
                    sourceIn: .zero,
                    duration: try RationalTime(num: 3, den: 4)
                )
            ],
            music: nil,
            seed: 1
        )

        let expectedCut = try RationalTime(num: 1, den: 4)
        #expect(plan.cutTimes == [expectedCut])
    }
}
