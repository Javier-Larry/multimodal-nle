// swiftlint:disable file_length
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

/// One concrete, explainable problem in a cut. Codes are stable so a model, a
/// gate, and the UI can all refer to the same finding; `message` carries the
/// numbers a human or a model needs to fix it.
public struct EditFinding: Codable, Hashable, Sendable {
    public enum Severity: String, Codable, Sendable {
        case error
        case warning
        case info
    }

    public enum Code: String, Codable, Sendable {
        case jumpCut = "jump_cut"
        case flashFrame = "flash_frame"
        case textReadingSpeed = "text_reading_speed"
        case textOverlap = "text_overlap"
        case textOverflow = "text_overflow"
        case textUnsafe = "text_unsafe"
        case lateHook = "late_hook"
        case blueprintMissingSlot = "blueprint_missing_slot"
        case blueprintOrder = "blueprint_order"
        case blueprintDuration = "blueprint_duration"
        case blueprintAnchor = "blueprint_anchor"
        case adjacentRepeat = "adjacent_repeat"
    }

    public let severity: Severity
    public let code: Code
    public let message: String
    public let clipID: ClipID?
    /// Destination seconds the finding refers to, when it has a position.
    public let timeSeconds: Double?

    public init(
        severity: Severity,
        code: Code,
        message: String,
        clipID: ClipID? = nil,
        timeSeconds: Double? = nil
    ) {
        self.severity = severity
        self.code = code
        self.message = message
        self.clipID = clipID
        self.timeSeconds = timeSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case severity
        case code
        case message
        case clipID = "clip_id"
        case timeSeconds = "time_seconds"
    }
}

/// Deterministic, versioned structural score of one cut.
///
/// The evaluator never calls a model and never reads media: the same timeline
/// plus the same beat grid always produce the same numbers. Technical checks
/// hard-gate delivery; structural scores rank candidates.
public struct EditScore: Codable, Hashable, Sendable {
    /// Version 3 adds optional music-structure metrics (section/phrase
    /// boundary alignment, energy/density fit) and blueprint conformance.
    public static let evaluatorVersion = 3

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
    /// Adjacent shots on one video track that reuse the same asset a moment
    /// apart. A few are a style; many read as a mistake.
    public let jumpCuts: Int
    public let textIssues: [String]
    /// Seconds until the picture first changes (a cut or text appearing). Nil
    /// when nothing ever changes.
    public let hookSeconds: Double?
    /// Fraction of cuts landing on music section/phrase boundaries. Nil when
    /// no music structure was supplied or the structure is unusable.
    public let musicSectionAlignment: Double?
    /// How well cut density follows music energy (short shots on high-energy
    /// sections). Nil without a music structure.
    public let energyDensityFit: Double?
    /// Blueprint conformance 0...1. Nil when no blueprint was supplied.
    public let blueprintFit: Double?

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
        meanShotDuration: RationalTime?,
        jumpCuts: Int = 0,
        textIssues: [String] = [],
        hookSeconds: Double? = nil,
        musicSectionAlignment: Double? = nil,
        energyDensityFit: Double? = nil,
        blueprintFit: Double? = nil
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
        self.jumpCuts = jumpCuts
        self.textIssues = textIssues
        self.hookSeconds = hookSeconds
        self.musicSectionAlignment = musicSectionAlignment
        self.energyDensityFit = energyDensityFit
        self.blueprintFit = blueprintFit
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
        case jumpCuts = "jump_cuts"
        case textIssues = "text_issues"
        case hookSeconds = "hook_seconds"
        case musicSectionAlignment = "music_section_alignment"
        case energyDensityFit = "energy_density_fit"
        case blueprintFit = "blueprint_fit"
    }

    /// Version 1 reports predate the layout checks; they decode with neutral
    /// values instead of failing.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        evaluatorVersion = try container.decode(Int.self, forKey: .evaluatorVersion)
        technicalPass = try container.decode(Bool.self, forKey: .technicalPass)
        technicalIssues = try container.decode([String].self, forKey: .technicalIssues)
        beatAlignment = try container.decodeIfPresent(
            Double.self,
            forKey: .beatAlignment
        )
        pacingFit = try container.decode(Double.self, forKey: .pacingFit)
        durationVariation = try container.decode(
            Double.self,
            forKey: .durationVariation
        )
        transitionDensity = try container.decode(
            Double.self,
            forKey: .transitionDensity
        )
        shotCount = try container.decode(Int.self, forKey: .shotCount)
        shotDurations = try container.decode(
            [RationalTime].self,
            forKey: .shotDurations
        )
        meanShotDuration = try container.decodeIfPresent(
            RationalTime.self,
            forKey: .meanShotDuration
        )
        jumpCuts = try container.decodeIfPresent(Int.self, forKey: .jumpCuts) ?? 0
        textIssues = try container.decodeIfPresent(
            [String].self,
            forKey: .textIssues
        ) ?? []
        hookSeconds = try container.decodeIfPresent(
            Double.self,
            forKey: .hookSeconds
        )
        musicSectionAlignment = try container.decodeIfPresent(
            Double.self,
            forKey: .musicSectionAlignment
        )
        energyDensityFit = try container.decodeIfPresent(
            Double.self,
            forKey: .energyDensityFit
        )
        blueprintFit = try container.decodeIfPresent(
            Double.self,
            forKey: .blueprintFit
        )
    }
}

/// Delivery gates. Failures block the auto-edit run instead of shipping a cut
/// that is technically broken.
public struct EditScoreGates: Codable, Hashable, Sendable {
    public var minimumBeatAlignment: Double
    public var minimumPacingFit: Double
    public var requireTechnicalPass: Bool
    public var requireBeatAlignment: Bool
    /// Nil leaves jump cuts to the structural ranking.
    public var maximumJumpCuts: Int?
    public var requireCleanText: Bool
    /// Nil ignores how late the first change happens.
    public var maximumHookSeconds: Double?
    /// Optional music/blueprint gates. Each only applies when the score has
    /// the matching metric; a low-confidence or missing analysis never gates.
    public var minimumMusicSectionAlignment: Double?
    public var minimumEnergyDensityFit: Double?
    public var minimumBlueprintFit: Double?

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
        requireBeatAlignment: Bool = true,
        maximumJumpCuts: Int? = nil,
        requireCleanText: Bool = false,
        maximumHookSeconds: Double? = nil,
        minimumMusicSectionAlignment: Double? = nil,
        minimumEnergyDensityFit: Double? = nil,
        minimumBlueprintFit: Double? = nil
    ) {
        self.minimumBeatAlignment = minimumBeatAlignment
        self.minimumPacingFit = minimumPacingFit
        self.requireTechnicalPass = requireTechnicalPass
        self.requireBeatAlignment = requireBeatAlignment
        self.maximumJumpCuts = maximumJumpCuts
        self.requireCleanText = requireCleanText
        self.maximumHookSeconds = maximumHookSeconds
        self.minimumMusicSectionAlignment = minimumMusicSectionAlignment
        self.minimumEnergyDensityFit = minimumEnergyDensityFit
        self.minimumBlueprintFit = minimumBlueprintFit
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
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
        if let maximumJumpCuts, score.jumpCuts > maximumJumpCuts {
            failures.append("jump cuts \(score.jumpCuts) > \(maximumJumpCuts)")
        }
        if requireCleanText, !score.textIssues.isEmpty {
            failures.append("text: \(score.textIssues.joined(separator: "; "))")
        }
        if let maximumHookSeconds, let hook = score.hookSeconds,
           hook > maximumHookSeconds {
            let value = String(format: "%.1f", hook)
            failures.append("first change at \(value)s > \(maximumHookSeconds)s")
        }
        if let minimumMusicSectionAlignment,
           let alignment = score.musicSectionAlignment,
           alignment < minimumMusicSectionAlignment {
            failures.append(
                String(
                    format: "music section alignment %.2f < %.2f",
                    alignment,
                    minimumMusicSectionAlignment
                )
            )
        }
        if let minimumEnergyDensityFit,
           let fit = score.energyDensityFit,
           fit < minimumEnergyDensityFit {
            failures.append(
                String(
                    format: "energy density fit %.2f < %.2f",
                    fit,
                    minimumEnergyDensityFit
                )
            )
        }
        if let minimumBlueprintFit,
           let fit = score.blueprintFit,
           fit < minimumBlueprintFit {
            failures.append(
                String(
                    format: "blueprint fit %.2f < %.2f",
                    fit,
                    minimumBlueprintFit
                )
            )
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
        case maximumJumpCuts = "maximum_jump_cuts"
        case requireCleanText = "require_clean_text"
        case maximumHookSeconds = "maximum_hook_seconds"
        case minimumMusicSectionAlignment = "minimum_music_section_alignment"
        case minimumEnergyDensityFit = "minimum_energy_density_fit"
        case minimumBlueprintFit = "minimum_blueprint_fit"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        minimumBeatAlignment = try container.decode(
            Double.self,
            forKey: .minimumBeatAlignment
        )
        minimumPacingFit = try container.decode(
            Double.self,
            forKey: .minimumPacingFit
        )
        requireTechnicalPass = try container.decode(
            Bool.self,
            forKey: .requireTechnicalPass
        )
        requireBeatAlignment = try container.decode(
            Bool.self,
            forKey: .requireBeatAlignment
        )
        maximumJumpCuts = try container.decodeIfPresent(
            Int.self,
            forKey: .maximumJumpCuts
        )
        requireCleanText = try container.decodeIfPresent(
            Bool.self,
            forKey: .requireCleanText
        ) ?? false
        maximumHookSeconds = try container.decodeIfPresent(
            Double.self,
            forKey: .maximumHookSeconds
        )
        minimumMusicSectionAlignment = try container.decodeIfPresent(
            Double.self,
            forKey: .minimumMusicSectionAlignment
        )
        minimumEnergyDensityFit = try container.decodeIfPresent(
            Double.self,
            forKey: .minimumEnergyDensityFit
        )
        minimumBlueprintFit = try container.decodeIfPresent(
            Double.self,
            forKey: .minimumBlueprintFit
        )
    }
}

// swiftlint:enable file_length
