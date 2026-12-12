import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Edit score")
struct EditScoreTests {
    @Test("cuts on beats score a perfect alignment")
    func perfectAlignment() throws {
        let sequence = try makeMontage(durations: [0.5, 0.5, 0.5, 0.5])
        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext(beats: try makeBeats(bpm: 120, count: 8))
        )

        #expect(score.technicalPass)
        let alignment = try #require(score.beatAlignment)
        #expect(abs(alignment - 1) < 0.001)
        #expect(score.shotCount == 4)
        #expect(score.shotDurations.count == 4)
    }

    @Test("a cut on the half beat earns partial credit")
    func halfBeatCredit() throws {
        let sequence = try makeMontage(durations: [0.5, 0.5, 0.5, 0.5], shift: 0.25)
        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext(beats: try makeBeats(bpm: 120, count: 8))
        )

        let alignment = try #require(score.beatAlignment)
        #expect(abs(alignment - 0.6) < 0.02)
        #expect(alignment > 0.5)
        #expect(alignment < 0.7)
    }

    @Test("a cut far from any beat scores zero")
    func offBeatScoresZero() throws {
        let sequence = try makeMontage(durations: [0.5, 0.5, 0.5, 0.5], shift: 0.12)
        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext(beats: try makeBeats(bpm: 120, count: 8))
        )

        let alignment = try #require(score.beatAlignment)
        #expect(alignment < 0.001)
    }

    @Test("beat alignment is nil without beats or cuts")
    func alignmentRequiresBeats() throws {
        let single = try makeMontage(durations: [4])
        let withoutBeats = StructuralEvaluator.evaluate(
            sequence: single,
            context: try makeContext(beats: nil)
        )
        #expect(withoutBeats.beatAlignment == nil)

        let twoShots = try makeMontage(durations: [1, 1])
        let withoutGrid = StructuralEvaluator.evaluate(
            sequence: twoShots,
            context: try makeContext(beats: nil)
        )
        #expect(withoutGrid.beatAlignment == nil)
    }

    @Test("pacing fit rewards durations that match the requested style")
    func pacingFitMatchesStyle() throws {
        let fast = try makeMontage(durations: Array(repeating: 0.8, count: 8))
        let fastScore = StructuralEvaluator.evaluate(
            sequence: fast,
            context: try makeContext(style: .energetic, pacing: .fastCut)
        )
        #expect(fastScore.pacingFit > 0.7)

        let slow = try makeMontage(durations: Array(repeating: 4, count: 5))
        let slowScore = StructuralEvaluator.evaluate(
            sequence: slow,
            context: try makeContext(style: .energetic, pacing: .fastCut)
        )
        #expect(slowScore.pacingFit < 0.2)

        let slowContext = try makeContext(style: .cinematic, pacing: .slowBurn)
        let slowFit = StructuralEvaluator.evaluate(
            sequence: slow,
            context: slowContext
        )
        #expect(slowFit.pacingFit > 0.6)
    }

    @Test("pacing fit is not a uniform-duration bonus across styles")
    func pacingIsStyleConditioned() throws {
        let mixed = try makeMontage(durations: [0.6, 0.8, 1.0, 0.7, 0.9])
        let fast = StructuralEvaluator.evaluate(
            sequence: mixed,
            context: try makeContext(style: .energetic, pacing: .fastCut)
        )
        let slow = StructuralEvaluator.evaluate(
            sequence: mixed,
            context: try makeContext(style: .cinematic, pacing: .slowBurn)
        )

        #expect(fast.pacingFit > slow.pacingFit)
    }

    @Test("the track with the most shots is the montage track")
    func primaryTrackSelection() throws {
        let mainClips = try (0..<3).map { index in
            try makeClip(start: Double(index), end: Double(index + 1), asset: AssetID())
        }
        let overlayClips = [
            try makeClip(start: 0, end: 1, asset: AssetID())
        ]
        let overlay = try Track(kind: .video, clips: overlayClips)
        let main = try Track(kind: .video, clips: mainClips)
        let audio = try Track(
            kind: .audio,
            clips: [try makeClip(start: 0, end: 3, asset: AssetID())]
        )
        let sequence = try Sequence(name: "Two tracks", tracks: [overlay, main, audio])

        let primary = StructuralEvaluator.primaryVideoTrack(in: sequence)
        #expect(primary?.id == main.id)
        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext(beats: nil)
        )
        #expect(score.shotCount == 3)
    }

    @Test("gates fail a technicallly broken or misaligned cut")
    func gateFailures() throws {
        let sequence = try makeMontage(durations: [0.5, 0.5, 0.5])
        let misaligned = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext(beats: nil)
        )

        let failures = EditScoreGates.beatMontage.failures(for: misaligned)
        #expect(failures.contains { $0.contains("beat alignment") })
        #expect(!EditScoreGates.beatMontage.passes(misaligned))

        let aligned = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext(beats: try makeBeats(bpm: 120, count: 6))
        )
        #expect(EditScoreGates.beatMontage.passes(aligned))
    }

    @Test("beat grid rejects invalid values")
    func beatGridValidation() throws {
        let beat = Beat(time: try time(0.5), strength: 1)
        #expect(throws: EditScoreError.invalidBeatGrid) {
            _ = try BeatGrid(bpm: 0, beatPeriod: try time(0.5), beats: [beat])
        }
        #expect(throws: EditScoreError.invalidBeatGrid) {
            _ = try BeatGrid(
                bpm: 120,
                beatPeriod: try time(0.5),
                beats: [beat, beat]
            )
        }
        #expect(throws: EditScoreError.invalidBeatGrid) {
            _ = try BeatGrid(
                bpm: 120,
                beatPeriod: try time(0.5),
                beats: [Beat(time: try time(0.5), strength: 1.5)]
            )
        }
    }

    @Test("score and beat grid round-trip through JSON")
    func codableRoundTrip() throws {
        let grid = try makeBeats(bpm: 120, count: 4)
        let encoded = try JSONEncoder().encode(grid)
        let decoded = try JSONDecoder().decode(BeatGrid.self, from: encoded)
        #expect(decoded == grid)

        let score = StructuralEvaluator.evaluate(
            sequence: try makeMontage(durations: [0.5, 0.5, 0.5]),
            context: try makeContext(beats: grid)
        )
        let scoreData = try JSONEncoder().encode(score)
        let restored = try JSONDecoder().decode(EditScore.self, from: scoreData)
        #expect(restored == score)
        #expect(restored.evaluatorVersion == EditScore.evaluatorVersion)
    }

    @Test("time conversion keeps seconds exact enough for scoring")
    func editTimeConversion() throws {
        let half = try #require(EditTime.time(seconds: 0.5))
        #expect(EditTime.seconds(half) == 0.5)
        #expect(EditTime.time(seconds: .infinity) == nil)
    }

    // MARK: - Helpers

    private func makeContext(
        style: EditStyle = .energetic,
        pacing: EditPacing = .fastCut,
        beats: BeatGrid? = nil
    ) throws -> EditScoreContext {
        EditScoreContext(
            style: style,
            pacing: pacing,
            frameRate: try RationalTime(num: 24, den: 1),
            beats: beats
        )
    }

    private func makeBeats(bpm: Double, count: Int) throws -> BeatGrid {
        let period = 60 / bpm
        let beats = (0..<count).map { index in
            Beat(
                time: EditTime.time(seconds: Double(index) * period, denominator: 44100)
                    ?? .zero,
                strength: 1
            )
        }
        let periodTime = EditTime.time(seconds: period, denominator: 44100) ?? .zero
        return try BeatGrid(bpm: bpm, beatPeriod: periodTime, beats: beats)
    }

    private func makeMontage(
        durations: [Double],
        shift: Double = 0
    ) throws -> Sequence {
        let asset = AssetID()
        var clips: [Clip] = []
        var cursor = shift
        for duration in durations {
            let clip = try makeClip(
                start: cursor,
                end: cursor + duration,
                asset: asset,
                sourceStart: 0
            )
            clips.append(clip)
            cursor += duration
        }
        let track = try Track(kind: .video, clips: clips)
        return try Sequence(name: "Montage", tracks: [track])
    }

    private func makeClip(
        start: Double,
        end: Double,
        asset: AssetID,
        sourceStart: Double = 0
    ) throws -> Clip {
        try Clip(
            assetID: asset,
            sourceRange: try TimeRange(
                start: time(sourceStart),
                end: time(sourceStart + (end - start))
            ),
            destRange: try TimeRange(start: time(start), end: time(end))
        )
    }

    private func time(_ seconds: Double) throws -> RationalTime {
        try RationalTime(num: Int64((seconds * 1000).rounded()), den: 1000)
    }
}
