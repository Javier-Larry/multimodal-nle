import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Auto cut loop")
struct AutoCutLoopTests {
    @Test("the winner ranks first and passes the structural gates")
    func winnerPassesGates() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            mustInclude: Array(fixture.visualIDs.prefix(1))
        )
        let outcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()

        #expect(outcome.candidates.count == 4)
        let top = try #require(outcome.candidates.map(\.rank).max())
        #expect(outcome.winner.rank >= top - 1e-9)
        #expect(outcome.passedGates)
        #expect(outcome.gateFailures.isEmpty)
        #expect(outcome.winner.compiled.sequence.duration == brief.targetDuration)
        let alignment = try #require(outcome.winner.score.beatAlignment)
        // Fixture beats alternate strong (1.0) and weak (0.8) so the weighted
        // alignment sits in the 0.8...1.0 band even when every cut is on a beat.
        #expect(alignment > 0.8)
        #expect(outcome.winner.score.pacingFit > 0.6)

        var previousRank = outcome.candidates.map(\.rank).max() ?? 0
        for refinement in outcome.refinements {
            #expect(refinement.rankBefore > previousRank - 1e-9)
            #expect(refinement.rankAfter > refinement.rankBefore)
            previousRank = refinement.rankAfter
        }
        #expect(outcome.winner.rank >= previousRank - 1e-9)
    }

    @Test("the same brief and seed reproduce the same winner")
    func deterministicLoop() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )
        let loop = AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        )
        let first = try loop.run()
        let second = try loop.run()

        #expect(first.winner.plan == second.winner.plan)
        #expect(first.candidates.map(\.rank) == second.candidates.map(\.rank))
        #expect(first.refinements == second.refinements)
    }

    @Test("fast cut and slow burn converge on different shot counts")
    func pacingShapesTheCut() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let fastBrief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            style: .energetic,
            pacing: .fastCut
        )
        let slowBrief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            style: .cinematic,
            pacing: .slowBurn
        )
        let fast = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: fastBrief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()
        let slow = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: slowBrief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()

        #expect(fast.winner.score.shotCount > slow.winner.score.shotCount)
        let fastMean = try #require(fast.winner.score.meanShotDuration)
        let slowMean = try #require(slow.winner.score.meanShotDuration)
        #expect(EditTime.seconds(fastMean) < EditTime.seconds(slowMean))
    }

    @Test("refinement merges shots until the slow pacing fits")
    func refinementImprovesPacing() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            style: .cinematic,
            pacing: .slowBurn
        )
        let outcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()

        #expect(!outcome.refinements.isEmpty)
        let initialShots = outcome.candidates.map(\.score.shotCount).min() ?? 0
        #expect(outcome.winner.score.shotCount < initialShots)
        #expect(outcome.winner.score.pacingFit > 0.9)
        #expect(outcome.passedGates)
    }

    @Test("the default loop reports the reason it stopped")
    func defaultStopReason() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            style: .cinematic,
            pacing: .slowBurn
        )
        let outcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()

        #expect(outcome.passedGates)
        #expect(outcome.stopReason == .noImprovement)
        #expect(outcome.refinements.allSatisfy { $0.rankAfter > $0.rankBefore })
    }

    @Test("the optional gate early stop ends at the first passing candidate")
    func gateEarlyStop() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            style: .cinematic,
            pacing: .slowBurn
        )
        let defaultOutcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()
        let early = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate,
            configuration: AutoCutConfiguration(stopWhenGatesPass: true)
        ).run()

        #expect(early.passedGates)
        #expect(early.stopReason == .gatesSatisfied)
        #expect(early.refinements.isEmpty)
        #expect(early.refinements.count < defaultOutcome.refinements.count)
        // Passing the minimum gates is not the same as exhausting quality
        // moves; this is why early stop is optional for now.
        #expect(early.winner.score.pacingFit < defaultOutcome.winner.score.pacingFit)
    }

    @Test("a zero refinement budget leaves the gate failures unresolved")
    func refinementLimitStopReason() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            style: .cinematic,
            pacing: .slowBurn
        )
        var gates = EditScoreGates.beatMontage
        gates.minimumBeatAlignment = 1.01
        gates.minimumPacingFit = 1.01
        let outcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate,
            configuration: AutoCutConfiguration(
                gates: gates,
                maxRefinementSteps: 0
            )
        ).run()

        #expect(!outcome.passedGates)
        #expect(outcome.stopReason == .refinementLimit)
        #expect(!outcome.gateFailures.isEmpty)
        let bestInitial = try #require(outcome.candidates.map(\.rank).max())
        #expect(outcome.winner.rank >= bestInitial - 1e-9)
    }

    @Test("a report round-trips to JSON")
    func reportEncodes() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )
        let outcome = try AutoCutLoop(
            catalog: fixture.catalog,
            brief: brief,
            beats: beats,
            frameRate: AutoEditFixtures.frameRate
        ).run()
        let report = AutoCutReport.make(
            outcome: outcome,
            brief: brief,
            beats: beats,
            export: nil,
            outputPath: "/tmp/out.mp4",
            fileSizeBytes: 123
        )

        let data = try JSONEncoder().encode(report)
        #expect(String(data: data, encoding: .utf8)?.contains("\"stop_reason\"") == true)
        let restored = try JSONDecoder().decode(AutoCutReport.self, from: data)
        #expect(restored.winnerPlan == outcome.winner.plan)
        #expect(restored.winnerScore == outcome.winner.score)
        #expect(restored.candidates.count == 4)
        #expect(restored.evaluatorVersion == EditScore.evaluatorVersion)
        #expect(restored.stopReason == outcome.stopReason)
        #expect(restored.bpm > 0)
    }
}
