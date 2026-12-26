import Foundation
import TimelineCore

extension StructuralEvaluator {
    /// A cut is "on the song's structure" when it lands within this window of
    /// a section edge or bar/phrase boundary.
    public static let musicBoundaryToleranceSeconds = 0.06
    /// High-energy sections expect short shots; low-energy sections expect
    /// longer ones. The pair brackets the expected shot length.
    static let highEnergyShotSeconds = 0.8
    static let lowEnergyShotSeconds = 3.2
    static let energyDensitySigma = 0.6

    /// Fraction of cuts landing on a music section or phrase boundary.
    public static func musicSectionAlignment(
        cuts: [Double],
        structure: MusicStructure
    ) -> Double? {
        guard !cuts.isEmpty else { return nil }
        let boundaries = structure.alignmentBoundaries.map(EditTime.seconds)
        guard !boundaries.isEmpty else { return nil }
        var matched = 0
        for cut in cuts {
            let nearest = boundaries.map { abs($0 - cut) }.min() ?? .infinity
            if nearest <= musicBoundaryToleranceSeconds {
                matched += 1
            }
        }
        return Double(matched) / Double(cuts.count)
    }

    /// How well shot lengths follow the music's energy: shorter shots on
    /// high-energy sections, longer shots on quiet sections.
    public static func energyDensityFit(
        shots: [Clip],
        structure: MusicStructure
    ) -> Double? {
        energyDensityFit(
            spans: shots.map {
                (
                    start: EditTime.seconds($0.destRange.start),
                    duration: EditTime.seconds($0.destRange.duration)
                )
            },
            structure: structure
        )
    }

    /// Shot spans (destination seconds) overload for planners that have not
    /// compiled clips yet.
    public static func energyDensityFit(
        spans: [(start: Double, duration: Double)],
        structure: MusicStructure
    ) -> Double? {
        guard !spans.isEmpty, !structure.sections.isEmpty else { return nil }
        var total = 0.0
        for shot in spans {
            let duration = shot.duration
            guard duration > 0 else { continue }
            let midpoint = shot.start + duration / 2
            let energy = structure.energy(atSeconds: midpoint)
            let target = lowEnergyShotSeconds
                - (lowEnergyShotSeconds - highEnergyShotSeconds) * energy
            guard target > 0 else { continue }
            let delta = log(duration / target) / energyDensitySigma
            total += exp(-0.5 * delta * delta)
        }
        let count = Double(max(spans.count, 1))
        return min(1, max(0, total / count))
    }

    static func musicMetrics(
        shots: [Clip],
        structure: MusicStructure
    ) -> (sectionAlignment: Double?, energyDensityFit: Double?) {
        let cuts = shots.dropFirst().map { EditTime.seconds($0.destRange.start) }
        return (
            musicSectionAlignment(cuts: Array(cuts), structure: structure),
            energyDensityFit(shots: shots, structure: structure)
        )
    }
}
