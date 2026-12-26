// swiftlint:disable function_body_length cyclomatic_complexity type_body_length
import Accelerate
import AVFoundation
import EditTools
import Foundation
import TimelineCore

public enum MusicStructureAnalysisError: Error, Equatable, Sendable {
    case unreadableAudio(URL)
    case noAudioTrack(URL)
    case audioTooShort
    case invalidSamples
}

/// Deterministic music structure analysis on decoded audio.
///
/// It estimates tempo with the same local beat search the beat grid uses,
/// measures normalized bar energy, splits the track where energy changes, and
/// labels sections by energy/position. No model, no network, same file -> same
/// structure. Low-confidence results are marked as such so the scoring layer
/// can treat them as advisory.
public struct MusicStructureAnalyzer: Sendable {
    public let sampleRate: Double
    public let beatsPerBar: Int
    public let minimumEnergyChange: Double
    public let minimumBarsPerSection: Int
    public let maximumSections: Int

    public init(
        sampleRate: Double = 22050,
        beatsPerBar: Int = 4,
        minimumEnergyChange: Double = 0.22,
        minimumBarsPerSection: Int = 2,
        maximumSections: Int = 8
    ) {
        self.sampleRate = sampleRate
        self.beatsPerBar = beatsPerBar
        self.minimumEnergyChange = minimumEnergyChange
        self.minimumBarsPerSection = minimumBarsPerSection
        self.maximumSections = maximumSections
    }

    public func analyze(url: URL) async throws -> MusicStructure {
        let samples: [Float]
        do {
            samples = try await BeatAnalyzer.decodeMono(url: url, sampleRate: sampleRate)
        } catch BeatAnalyzerError.noAudioTrack {
            throw MusicStructureAnalysisError.noAudioTrack(url)
        } catch {
            throw MusicStructureAnalysisError.unreadableAudio(url)
        }
        return try Self.analyze(
            samples: samples,
            sampleRate: sampleRate,
            beatsPerBar: beatsPerBar,
            minimumEnergyChange: minimumEnergyChange,
            minimumBarsPerSection: minimumBarsPerSection,
            maximumSections: maximumSections
        )
    }

    static func analyze(
        samples: [Float],
        sampleRate: Double,
        beatsPerBar: Int = 4,
        minimumEnergyChange: Double = 0.22,
        minimumBarsPerSection: Int = 2,
        maximumSections: Int = 8
    ) throws -> MusicStructure {
        guard sampleRate > 0 else {
            throw MusicStructureAnalysisError.invalidSamples
        }
        let durationSeconds = Double(samples.count) / sampleRate
        guard durationSeconds >= 1 else {
            throw MusicStructureAnalysisError.audioTooShort
        }
        guard let duration = EditTime.time(seconds: durationSeconds) else {
            throw MusicStructureAnalysisError.invalidSamples
        }

        // Tempo from the onset envelope; fall back to a neutral 120 BPM grid
        // with low confidence rather than failing on ambient material.
        let hopSize = 512
        let windowSize = 1024
        let envelope = BeatAnalyzer.onsetEnvelope(
            samples: samples,
            hopSize: hopSize,
            windowSize: windowSize
        )
        let frameRate = sampleRate / Double(hopSize)
        let tempo = BeatGridBuilder.estimateTempo(
            envelope: envelope,
            frameRate: frameRate
        )
        let bpm = tempo?.bpm ?? 120
        let beatSeconds = tempo.map { $0.periodFrames / frameRate } ?? 0.5
        let beatConfidence: Double = tempo == nil ? 0.25 : 0.75
        guard let beatPeriod = EditTime.time(seconds: beatSeconds, denominator: 44100) else {
            throw MusicStructureAnalysisError.invalidSamples
        }

        let barSeconds = beatSeconds * Double(beatsPerBar)
        let barCount = max(1, Int((durationSeconds / barSeconds).rounded(.up)))
        let rawEnergies = barEnergies(
            samples: samples,
            sampleRate: sampleRate,
            barSeconds: barSeconds,
            barCount: barCount
        )
        let peak = rawEnergies.max() ?? 0
        let peakDb = peak > 0 ? 20 * log10(peak) : -120
        let energies = peak > 0
            ? rawEnergies.map { min(1, max(0, $0 / peak)) }
            : [Double](repeating: 0, count: rawEnergies.count)

        let boundaries = sectionBoundaries(
            energies: energies,
            barCount: barCount,
            minimumEnergyChange: minimumEnergyChange,
            minimumBars: minimumBarsPerSection,
            maximumSections: maximumSections
        )
        let rawSections = buildSections(
            boundaries: boundaries,
            barCount: barCount,
            energies: energies,
            barSeconds: barSeconds,
            durationSeconds: durationSeconds
        )
        var sections = labelSections(
            rawSections,
            peakDb: peakDb,
            barSeconds: barSeconds,
            durationSeconds: durationSeconds
        )
        guard !sections.isEmpty else {
            throw MusicStructureAnalysisError.invalidSamples
        }
        // Guarantee exact end coverage matching the decoded duration.
        if let last = sections.last, last.end < duration {
            sections[sections.count - 1] = try MusicSection(
                label: last.label,
                start: last.start,
                end: duration,
                energy: last.energy,
                confidence: last.confidence
            )
        }
        let phraseBoundaries = phraseTimes(
            barSeconds: barSeconds,
            barCount: barCount,
            durationSeconds: durationSeconds
        )
        let clarity: Double
        if sections.count > 1 {
            let sorted = energies.sorted()
            let median = sorted[sorted.count / 2]
            let contrast = rawEnergies.isEmpty
                ? 0
                : abs((rawEnergies.max() ?? 0) - median) / max(peak, 1e-6)
            clarity = min(1, max(0, Double(contrast)))
        } else {
            clarity = 0
        }
        let silencePenalty = peakDb < -50 ? 0.1 : 1.0
        let confidence = min(
            1,
            max(0, (0.45 * beatConfidence + 0.35 * clarity + 0.2) * silencePenalty)
        )
        let adjustedSections = try sections.map { section in
            try MusicSection(
                label: section.label,
                start: section.start,
                end: section.end,
                energy: section.energy,
                confidence: min(1, max(0, section.confidence * silencePenalty))
            )
        }
        return try MusicStructure(
            bpm: bpm,
            beatPeriod: beatPeriod,
            beatsPerBar: beatsPerBar,
            duration: duration,
            sections: adjustedSections,
            phraseBoundaries: phraseBoundaries,
            confidence: confidence
        )
    }

    // MARK: - Energy

    private static func barEnergies(
        samples: [Float],
        sampleRate: Double,
        barSeconds: Double,
        barCount: Int
    ) -> [Double] {
        let hop = max(1, Int(sampleRate * 0.05))
        let frameCount = max(0, samples.count / hop)
        guard frameCount > 0 else { return [Double](repeating: 0, count: barCount) }
        var rmsFrames = [Double](repeating: 0, count: frameCount)
        for index in 0..<frameCount {
            var rms: Float = 0
            samples.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                vDSP_rmsqv(base + index * hop, 1, &rms, vDSP_Length(hop))
            }
            rmsFrames[index] = Double(rms)
        }
        var result: [Double] = []
        result.reserveCapacity(barCount)
        for bar in 0..<barCount {
            let startFrame = Int(Double(bar) * barSeconds / 0.05)
            let endFrame = min(rmsFrames.count, Int(Double(bar + 1) * barSeconds / 0.05))
            guard startFrame < endFrame else {
                result.append(0)
                continue
            }
            var sum = 0.0
            for frame in startFrame..<endFrame {
                sum += rmsFrames[frame] * rmsFrames[frame]
            }
            result.append((sum / Double(endFrame - startFrame)).squareRoot())
        }
        return result
    }

    private static func sectionBoundaries(
        energies: [Double],
        barCount: Int,
        minimumEnergyChange: Double,
        minimumBars: Int,
        maximumSections: Int
    ) -> [Int] {
        guard barCount >= minimumBars * 2 else { return [] }
        let minBars = max(1, minimumBars)
        var candidates: [(index: Int, delta: Double)] = []
        for index in minBars..<barCount where barCount - index >= minBars {
            let delta = abs(energies[index] - energies[index - 1])
            if delta >= minimumEnergyChange {
                candidates.append((index, delta))
            }
        }
        candidates.sort { left, right in
            if left.delta == right.delta { return left.index < right.index }
            return left.delta > right.delta
        }
        var selected: [Int] = []
        for candidate in candidates {
            guard selected.count < max(0, maximumSections - 1) else { break }
            if selected.contains(where: { abs($0 - candidate.index) < minBars }) {
                continue
            }
            selected.append(candidate.index)
        }
        if selected.count < maximumSections - 1 {
            // Also consider regular phrase boundaries when no sharp energy
            // change exists, so a steady song still exposes phrase structure.
            var index = beatsPhraseBars
            while index < barCount - minBars {
                if index >= minBars,
                   !selected.contains(where: { abs($0 - index) < minBars }),
                   selected.count < maximumSections - 1 {
                    selected.append(index)
                }
                index += beatsPhraseBars
            }
        }
        return selected.sorted()
    }

    private static let beatsPhraseBars = 4

    private struct RawSection {
        let barStart: Int
        let barEnd: Int
        let energy: Double
    }

    private static func buildSections(
        boundaries: [Int],
        barCount: Int,
        energies: [Double],
        barSeconds: Double,
        durationSeconds: Double
    ) -> [RawSection] {
        let edges = [0] + boundaries + [barCount]
        var sections: [RawSection] = []
        for index in 0..<(edges.count - 1) {
            let start = edges[index]
            let end = edges[index + 1]
            guard end > start else { continue }
            let slice = energies[start..<end]
            let energy = slice.isEmpty ? 0 : slice.reduce(0, +) / Double(slice.count)
            sections.append(RawSection(barStart: start, barEnd: end, energy: energy))
        }
        if sections.isEmpty {
            let energy = energies.reduce(0, +) / Double(max(energies.count, 1))
            sections.append(RawSection(barStart: 0, barEnd: barCount, energy: energy))
        }
        return sections
    }

    private static func labelSections(
        _ raw: [RawSection],
        peakDb: Double,
        barSeconds: Double,
        durationSeconds: Double
    ) -> [MusicSection] {
        let energies = raw.map(\.energy)
        let mean = energies.reduce(0, +) / Double(max(energies.count, 1))
        let variance = energies.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
            / Double(max(energies.count, 1))
        let std = variance.squareRoot()
        let high = min(1, mean + max(0.1, 0.5 * std))
        let low = max(0, mean - max(0.1, 0.5 * std))
        var sections: [MusicSection] = []
        var previousLabel: MusicSection.Label = .unknown
        for (index, section) in raw.enumerated() {
            let isFirst = index == 0
            let isLast = index == raw.count - 1
            let energy = section.energy
            let label: MusicSection.Label
            if peakDb < -50 {
                label = .unknown
            } else if raw.count == 1 {
                label = .unknown
            } else if isFirst, energy < mean - std * 0.25 || energy < 0.45 {
                label = .intro
            } else if isLast, energy < mean - std * 0.25 || energy < 0.45 {
                label = .outro
            } else if energy >= high {
                label = .peak
            } else if energy <= low {
                label = (previousLabel == .peak || previousLabel == .build)
                    ? .breakdown
                    : .lowEnergy
            } else if index > 0, index < raw.count - 1 {
                let slope = energy - raw[index - 1].energy
                label = slope > 0.12 ? .build : .unknown
            } else {
                label = energy >= mean ? .peak : .lowEnergy
            }
            let confidence: Double
            switch label {
            case .unknown:
                confidence = 0.3
            case .build:
                confidence = 0.55
            default:
                confidence = min(1, 0.55 + abs(energy - mean) * 1.5)
            }
            guard let start = EditTime.time(
                seconds: Double(section.barStart) * barSeconds
            ), let end = EditTime.time(
                seconds: min(Double(section.barEnd) * barSeconds, durationSeconds)
            ) else {
                continue
            }
            let resolvedEnd = end > start ? end : start
            guard resolvedEnd > start else { continue }
            if let built = try? MusicSection(
                label: label,
                start: start,
                end: resolvedEnd,
                energy: min(1, max(0, energy)),
                confidence: confidence
            ) {
                sections.append(built)
                previousLabel = label
            }
        }
        return sections
    }

    private static func phraseTimes(
        barSeconds: Double,
        barCount: Int,
        durationSeconds: Double
    ) -> [RationalTime] {
        var times: [RationalTime] = []
        var bar = beatsPhraseBars
        while bar < barCount {
            let seconds = Double(bar) * barSeconds
            guard seconds < durationSeconds - 0.05 else { break }
            if let time = EditTime.time(seconds: seconds) {
                times.append(time)
            }
            bar += beatsPhraseBars
        }
        return times
    }
}

// swiftlint:enable function_body_length cyclomatic_complexity type_body_length
