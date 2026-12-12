import Foundation
import TimelineCore

/// Creative vocabulary shared by the brief, the planner, and the evaluator.
public enum EditStyle: String, CaseIterable, Codable, Hashable, Sendable {
    case energetic
    case cinematic
    case vlog
    case documentary
}

/// How tightly shots are cut. The evaluator compares actual shot durations
/// against the distribution this pacing expects instead of rewarding uniform
/// durations, which would push every style toward the same rhythm.
public enum EditPacing: String, CaseIterable, Codable, Hashable, Sendable {
    case fastCut
    case moderate
    case slowBurn
}

public enum EditScoreError: Error, Equatable, Sendable {
    case invalidBeatGrid
    case invalidBrief(String)
}

/// One detected beat with a 0…1 onset strength.
public struct Beat: Codable, Hashable, Sendable {
    public let time: RationalTime
    public let strength: Double

    public init(time: RationalTime, strength: Double) {
        self.time = time
        self.strength = strength
    }

    private enum CodingKeys: String, CodingKey {
        case time
        case strength
    }
}

/// Beat grid produced by L2 audio analysis and consumed by the evaluator.
///
/// Times are exact `RationalTime` values on the audio's timeline. Strength is
/// normalized onset energy, so a cut on a downbeat can score higher than a cut
/// on a weak subdivision.
public struct BeatGrid: Codable, Hashable, Sendable {
    public let bpm: Double
    public let beatPeriod: RationalTime
    public let beats: [Beat]

    public init(
        bpm: Double,
        beatPeriod: RationalTime,
        beats: [Beat]
    ) throws(EditScoreError) {
        guard bpm.isFinite, bpm > 0, beatPeriod > .zero else {
            throw .invalidBeatGrid
        }
        var previous: RationalTime?
        for beat in beats {
            guard beat.strength.isFinite, (0...1).contains(beat.strength) else {
                throw .invalidBeatGrid
            }
            if let previous, beat.time <= previous {
                throw .invalidBeatGrid
            }
            previous = beat.time
        }
        self.bpm = bpm
        self.beatPeriod = beatPeriod
        self.beats = beats
    }

    public var beatTimes: [RationalTime] {
        beats.map(\.time)
    }

    private enum CodingKeys: String, CodingKey {
        case bpm
        case beatPeriod = "beat_period"
        case beats
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                bpm: try container.decode(Double.self, forKey: .bpm),
                beatPeriod: try container.decode(RationalTime.self, forKey: .beatPeriod),
                beats: try container.decode([Beat].self, forKey: .beats)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .beats,
                in: container,
                debugDescription: "Invalid beat grid: \(error)"
            )
        }
    }
}

/// Deterministic, reproducible structural score of one cut.
///
/// The evaluator never calls a model and never reads media: the same timeline
/// plus the same beat grid always produce the same numbers. Technical checks
/// hard-gate delivery; structural scores rank candidates.
public struct EditScore: Codable, Hashable, Sendable {
    public static let evaluatorVersion = 1

    public let evaluatorVersion: Int
    public let technicalPass: Bool
    public let technicalIssues: [String]
    /// Nil when the brief has no music or the timeline has fewer than two shots.
    public let beatAlignment: Double?
    public let pacingFit: Double
    public let durationVariation: Double
    public let transitionDensity: Double
    public let shotCount: Int
    public let shotDurations: [RationalTime]
    public let meanShotDuration: RationalTime?

    public init(
        evaluatorVersion: Int = EditScore.evaluatorVersion,
        technicalPass: Bool,
        technicalIssues: [String],
        beatAlignment: Double?,
        pacingFit: Double,
        durationVariation: Double,
        transitionDensity: Double,
        shotCount: Int,
        shotDurations: [RationalTime],
        meanShotDuration: RationalTime?
    ) {
        self.evaluatorVersion = evaluatorVersion
        self.technicalPass = technicalPass
        self.technicalIssues = technicalIssues
        self.beatAlignment = beatAlignment
        self.pacingFit = pacingFit
        self.durationVariation = durationVariation
        self.transitionDensity = transitionDensity
        self.shotCount = shotCount
        self.shotDurations = shotDurations
        self.meanShotDuration = meanShotDuration
    }

    private enum CodingKeys: String, CodingKey {
        case evaluatorVersion = "evaluator_version"
        case technicalPass = "technical_pass"
        case technicalIssues = "technical_issues"
        case beatAlignment = "beat_alignment"
        case pacingFit = "pacing_fit"
        case durationVariation = "duration_variation"
        case transitionDensity = "transition_density"
        case shotCount = "shot_count"
        case shotDurations = "shot_durations"
        case meanShotDuration = "mean_shot_duration"
    }
}

/// Delivery gates. Failures block the auto-edit run instead of shipping a cut
/// that is technically broken.
public struct EditScoreGates: Codable, Hashable, Sendable {
    public var minimumBeatAlignment: Double
    public var minimumPacingFit: Double
    public var requireTechnicalPass: Bool
    public var requireBeatAlignment: Bool

    public static let beatMontage = EditScoreGates(
        minimumBeatAlignment: 0.8,
        minimumPacingFit: 0.55,
        requireTechnicalPass: true,
        requireBeatAlignment: true
    )

    public init(
        minimumBeatAlignment: Double = 0.8,
        minimumPacingFit: Double = 0.55,
        requireTechnicalPass: Bool = true,
        requireBeatAlignment: Bool = true
    ) {
        self.minimumBeatAlignment = minimumBeatAlignment
        self.minimumPacingFit = minimumPacingFit
        self.requireTechnicalPass = requireTechnicalPass
        self.requireBeatAlignment = requireBeatAlignment
    }

    public func failures(for score: EditScore) -> [String] {
        var failures: [String] = []
        if requireTechnicalPass, !score.technicalPass {
            let issues = score.technicalIssues.joined(separator: "; ")
            failures.append("technical: \(issues)")
        }
        if let alignment = score.beatAlignment {
            if alignment < minimumBeatAlignment {
                let value = String(format: "%.2f", alignment)
                let minimum = String(format: "%.2f", minimumBeatAlignment)
                failures.append("beat alignment \(value) < \(minimum)")
            }
        } else if requireBeatAlignment {
            failures.append("beat alignment: no beats or cuts to compare")
        }
        if score.pacingFit < minimumPacingFit {
            let value = String(format: "%.2f", score.pacingFit)
            let minimum = String(format: "%.2f", minimumPacingFit)
            failures.append("pacing fit \(value) < \(minimum)")
        }
        return failures
    }

    public func passes(_ score: EditScore) -> Bool {
        failures(for: score).isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case minimumBeatAlignment = "minimum_beat_alignment"
        case minimumPacingFit = "minimum_pacing_fit"
        case requireTechnicalPass = "require_technical_pass"
        case requireBeatAlignment = "require_beat_alignment"
    }
}

/// Exact conversions kept in one place so scoring never invents a second time
/// representation. `RationalTime` stays the only timeline time type.
public enum EditTime {
    public static func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }

    public static func time(
        seconds: Double,
        denominator: Int64 = 44100
    ) -> RationalTime? {
        guard seconds.isFinite, denominator > 0 else { return nil }
        let scaled = seconds * Double(denominator)
        guard scaled.isFinite, abs(scaled) < 9e15 else { return nil }
        return try? RationalTime(num: Int64(scaled.rounded()), den: denominator)
    }
}
