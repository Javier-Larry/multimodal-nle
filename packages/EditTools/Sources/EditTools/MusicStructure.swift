import Foundation
import TimelineCore

public enum MusicStructureError: Error, Equatable, Sendable {
    case invalidStructure(String)
}

/// One labeled stretch of a music bed. Labels are coarse on purpose: the
/// evaluator only needs enough structure to reward cuts that follow the song,
/// not a full transcription.
public struct MusicSection: Codable, Hashable, Sendable {
    public enum Label: String, CaseIterable, Codable, Hashable, Sendable {
        case intro
        case lowEnergy
        case build
        case peak
        case breakdown
        case outro
        case unknown
    }

    public let label: Label
    public let start: RationalTime
    public let end: RationalTime
    /// Normalized 0...1 energy of the section.
    public let energy: Double
    /// 0...1 confidence in the label; low-confidence structures are advisory.
    public let confidence: Double

    public init(
        label: Label,
        start: RationalTime,
        end: RationalTime,
        energy: Double,
        confidence: Double
    ) throws(MusicStructureError) {
        guard start >= .zero, end > start else {
            throw .invalidStructure("section range must be positive and non-negative")
        }
        guard energy.isFinite, (0...1).contains(energy) else {
            throw .invalidStructure("section energy must be within 0...1")
        }
        guard confidence.isFinite, (0...1).contains(confidence) else {
            throw .invalidStructure("section confidence must be within 0...1")
        }
        self.label = label
        self.start = start
        self.end = end
        self.energy = energy
        self.confidence = confidence
    }

    public var duration: RationalTime {
        (try? end - start) ?? .zero
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case start
        case end
        case energy
        case confidence
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                label: try container.decode(Label.self, forKey: .label),
                start: try container.decode(RationalTime.self, forKey: .start),
                end: try container.decode(RationalTime.self, forKey: .end),
                energy: try container.decode(Double.self, forKey: .energy),
                confidence: try container.decode(Double.self, forKey: .confidence)
            )
        } catch let error as MusicStructureError {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Invalid music section: \(error)"
                )
            )
        }
    }
}

/// Deterministic structural description of a music bed: tempo, sections with
/// labels and energy, and bar/phrase boundaries. Pure data so the scoring
/// layer stays free of AVFoundation and models.
public struct MusicStructure: Codable, Hashable, Sendable {
    public let bpm: Double
    public let beatPeriod: RationalTime
    public let beatsPerBar: Int
    public let duration: RationalTime
    public let sections: [MusicSection]
    /// Internal bar/phrase boundaries where a cut reads as musically placed.
    public let phraseBoundaries: [RationalTime]
    /// Overall 0...1 confidence in the analysis.
    public let confidence: Double

    // swiftlint:disable:next cyclomatic_complexity
    public init(
        bpm: Double,
        beatPeriod: RationalTime,
        beatsPerBar: Int = 4,
        duration: RationalTime,
        sections: [MusicSection],
        phraseBoundaries: [RationalTime] = [],
        confidence: Double = 0.5
    ) throws(MusicStructureError) {
        guard bpm.isFinite, bpm > 0 else {
            throw .invalidStructure("bpm must be positive")
        }
        guard beatPeriod > .zero else {
            throw .invalidStructure("beatPeriod must be positive")
        }
        guard (1...16).contains(beatsPerBar) else {
            throw .invalidStructure("beatsPerBar must be within 1...16")
        }
        guard duration > .zero else {
            throw .invalidStructure("duration must be positive")
        }
        guard confidence.isFinite, (0...1).contains(confidence) else {
            throw .invalidStructure("confidence must be within 0...1")
        }
        guard !sections.isEmpty else {
            throw .invalidStructure("sections must not be empty")
        }
        var previousEnd: RationalTime?
        for section in sections {
            guard section.end <= duration else {
                throw .invalidStructure("section ends after the music duration")
            }
            if let previousEnd, section.start < previousEnd {
                throw .invalidStructure("sections must not overlap")
            }
            previousEnd = section.end
        }
        var previousBoundary: RationalTime?
        for boundary in phraseBoundaries {
            guard boundary >= .zero, boundary <= duration else {
                throw .invalidStructure("phrase boundary must be within the music duration")
            }
            if let previousBoundary, boundary <= previousBoundary {
                throw .invalidStructure("phrase boundaries must be strictly increasing")
            }
            previousBoundary = boundary
        }
        self.bpm = bpm
        self.beatPeriod = beatPeriod
        self.beatsPerBar = beatsPerBar
        self.duration = duration
        self.sections = sections
        self.phraseBoundaries = phraseBoundaries
        self.confidence = confidence
    }

    /// Internal instants where a cut can "land" on the song's structure:
    /// section edges and phrase/bar boundaries, without the outer edges.
    public var alignmentBoundaries: [RationalTime] {
        var values: [RationalTime] = []
        for section in sections {
            for candidate in [section.start, section.end]
            where candidate > .zero && candidate < duration {
                values.append(candidate)
            }
        }
        for boundary in phraseBoundaries where boundary > .zero && boundary < duration {
            values.append(boundary)
        }
        return Array(Set(values)).sorted()
    }

    /// Energy of the section containing `seconds`; nearest section otherwise.
    public func energy(atSeconds seconds: Double) -> Double {
        if let section = sections.first(where: {
            seconds >= EditTime.seconds($0.start) && seconds < EditTime.seconds($0.end)
        }) {
            return section.energy
        }
        return sections.min { left, right in
            distance(from: seconds, to: left) < distance(from: seconds, to: right)
        }?.energy ?? 0
    }

    public func label(atSeconds seconds: Double) -> MusicSection.Label {
        sections.first(where: {
            seconds >= EditTime.seconds($0.start) && seconds < EditTime.seconds($0.end)
        })?.label ?? .unknown
    }

    private func distance(from seconds: Double, to section: MusicSection) -> Double {
        let start = EditTime.seconds(section.start)
        let end = EditTime.seconds(section.end)
        if seconds < start {
            return start - seconds
        }
        if seconds > end {
            return seconds - end
        }
        return 0
    }

    private enum CodingKeys: String, CodingKey {
        case bpm
        case beatPeriod = "beat_period"
        case beatsPerBar = "beats_per_bar"
        case duration
        case sections
        case phraseBoundaries = "phrase_boundaries"
        case confidence
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                bpm: try container.decode(Double.self, forKey: .bpm),
                beatPeriod: try container.decode(RationalTime.self, forKey: .beatPeriod),
                beatsPerBar: try container.decodeIfPresent(
                    Int.self,
                    forKey: .beatsPerBar
                ) ?? 4,
                duration: try container.decode(RationalTime.self, forKey: .duration),
                sections: try container.decode([MusicSection].self, forKey: .sections),
                phraseBoundaries: try container.decodeIfPresent(
                    [RationalTime].self,
                    forKey: .phraseBoundaries
                ) ?? [],
                confidence: try container.decodeIfPresent(
                    Double.self,
                    forKey: .confidence
                ) ?? 0.5
            )
        } catch let error as MusicStructureError {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Invalid music structure: \(error)"
                )
            )
        }
    }
}
