import EditTools
import Foundation
import TimelineCore

/// Tempo and beat-grid estimation, split from audio decoding so the musical
/// part stays readable and independently testable.
enum BeatGridBuilder {
    struct TempoEstimate {
        let periodFrames: Double
        let bpm: Double
        let phaseFrames: Double
    }

    static func grid(
        envelope: [Float],
        frameRate: Double,
        tempo: TempoEstimate,
        hopSize: Int,
        windowSize: Int
    ) throws -> BeatGrid {
        let beats = buildBeats(
            envelope: envelope,
            frameRate: frameRate,
            periodFrames: tempo.periodFrames,
            phaseFrames: tempo.phaseFrames,
            windowOffset: windowOffset(hopSize: hopSize, windowSize: windowSize)
        )
        guard !beats.times.isEmpty,
              let periodTime = EditTime.time(
                  seconds: tempo.periodFrames / frameRate,
                  denominator: 44100
              ) else {
            throw BeatAnalyzerError.analysisFailed
        }
        let values = zip(beats.times, beats.strengths).map {
            Beat(time: $0.0, strength: $0.1)
        }
        return try BeatGrid(
            bpm: tempo.bpm,
            beatPeriod: periodTime,
            beats: values
        )
    }

    /// Direct search over beat periods and phases.
    ///
    /// Autocorrelation locks onto multiples of the beat (and then folds into
    /// the wrong tempo), which makes the grid drift across a 15 s montage. The
    /// search below scores the actual onset energy at the beat positions, so
    /// the period and phase that put the cut points on hits win.
    static func estimateTempo(
        envelope: [Float],
        frameRate: Double
    ) -> TempoEstimate? {
        guard envelope.count >= 64, frameRate > 0 else { return nil }
        let minPeriod = frameRate * 60 / 180
        let maxPeriod = frameRate * 60 / 80
        guard maxPeriod > minPeriod else { return nil }

        var period = minPeriod
        var bestPeriod = minPeriod
        var bestPhase = 0.0
        var bestScore = -Double.infinity
        while period <= maxPeriod {
            let phase = beatPhase(
                envelope: envelope,
                periodFrames: period,
                phaseStep: 0.25
            )
            if phase.score > bestScore {
                bestScore = phase.score
                bestPeriod = period
                bestPhase = phase.phase
            }
            period += 0.01
        }
        guard bestScore > 0 else { return nil }

        // Fine pass around the coarse winner: 0.002 frames is well below the
        // onset envelope resolution, so the accumulated grid drift stays tiny.
        let coarsePeriod = bestPeriod
        var finePeriod = max(minPeriod, coarsePeriod - 0.03)
        let fineLimit = min(maxPeriod, coarsePeriod + 0.03)
        while finePeriod <= fineLimit {
            let phase = beatPhase(
                envelope: envelope,
                periodFrames: finePeriod,
                phaseStep: 0.1
            )
            if phase.score > bestScore {
                bestScore = phase.score
                bestPeriod = finePeriod
                bestPhase = phase.phase
            }
            finePeriod += 0.002
        }

        let bpm = 60 * frameRate / bestPeriod
        guard bpm.isFinite, bpm > 0 else { return nil }
        return TempoEstimate(
            periodFrames: bestPeriod,
            bpm: min(180, max(80, bpm)),
            phaseFrames: bestPhase
        )
    }

    static func beatPhase(
        envelope: [Float],
        periodFrames: Double,
        phaseStep: Double
    ) -> (phase: Double, score: Double) {
        guard periodFrames >= 1, envelope.count > 2 else { return (0, 0) }
        let frameCount = Double(envelope.count)
        var bestPhase = 0.0
        var bestScore = 0.0
        var phase = 0.0
        let step = max(0.02, min(phaseStep, periodFrames / 8))
        while phase < periodFrames {
            var sum = 0.0
            var count = 0
            var position = phase
            while position < frameCount - 1 {
                sum += interpolate(envelope, at: position)
                count += 1
                position += periodFrames
            }
            if count > 0 {
                let score = sum / Double(count)
                if score > bestScore {
                    bestScore = score
                    bestPhase = phase
                }
            }
            phase += step
        }
        return (bestPhase, bestScore)
    }

    /// The envelope frame index is the window start. A click enters the window
    /// up to one hop early, so beat times are reported at the window centre.
    static func windowOffset(hopSize: Int, windowSize: Int) -> Double {
        hopSize > 0 ? Double(windowSize) / 2 / Double(hopSize) : 0
    }

    static func buildBeats(
        envelope: [Float],
        frameRate: Double,
        periodFrames: Double,
        phaseFrames: Double,
        windowOffset: Double
    ) -> (times: [RationalTime], strengths: [Double]) {
        guard periodFrames >= 1, envelope.count > 2, frameRate > 0 else {
            return ([], [])
        }
        let frameCount = Double(envelope.count)
        var times: [RationalTime] = []
        var strengths: [Double] = []
        var position = phaseFrames
        while position < frameCount {
            let strength = min(1, max(0, interpolate(envelope, at: position)))
            if let time = EditTime.time(
                seconds: (position + windowOffset) / frameRate,
                denominator: 44100
            ) {
                times.append(time)
                strengths.append(strength)
            }
            position += periodFrames
        }
        return (times, strengths)
    }

    static func interpolate(_ envelope: [Float], at position: Double) -> Double {
        let lower = Int(position.rounded(.down))
        guard lower >= 0, lower < envelope.count else { return 0 }
        let upper = min(lower + 1, envelope.count - 1)
        let fraction = position - Double(lower)
        return Double(envelope[lower]) * (1 - fraction)
            + Double(envelope[upper]) * fraction
    }
}
