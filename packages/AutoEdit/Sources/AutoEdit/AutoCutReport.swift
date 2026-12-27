import EditTools
import Foundation

public struct CandidateReport: Codable, Hashable, Sendable {
    public let name: String
    public let rank: Double
    public let shotCount: Int
    public let score: EditScore

    public init(name: String, rank: Double, shotCount: Int, score: EditScore) {
        self.name = name
        self.rank = rank
        self.shotCount = shotCount
        self.score = score
    }
}

/// Machine-readable record of one auto-edit run. It contains the brief, every
/// candidate's score, the refinement trace, gate failures, and the export
/// probe, so a bad delivery can be diagnosed without re-running the search.
public struct AutoCutReport: Codable, Sendable {
    public let brief: CreativeBrief
    public let bpm: Double
    public let beatCount: Int
    public let evaluatorVersion: Int
    public let candidates: [CandidateReport]
    public let winnerPlan: EditPlan
    public let winnerScore: EditScore
    public let refinements: [EditRefinement]
    public let gateFailures: [String]
    public let stopReason: AutoCutStopReason?
    public let export: ExportProbeResult?
    public let outputPath: String?
    public let fileSizeBytes: Int?
    public let musicStructure: MusicStructure?
    public let deliveryCheck: DeliveryCheckReport?

    public init(
        brief: CreativeBrief,
        bpm: Double,
        beatCount: Int,
        candidates: [CandidateReport],
        winnerPlan: EditPlan,
        winnerScore: EditScore,
        refinements: [EditRefinement],
        gateFailures: [String],
        export: ExportProbeResult?,
        outputPath: String?,
        fileSizeBytes: Int?,
        musicStructure: MusicStructure? = nil,
        deliveryCheck: DeliveryCheckReport? = nil,
        stopReason: AutoCutStopReason? = nil
    ) {
        self.brief = brief
        self.bpm = bpm
        self.beatCount = beatCount
        self.evaluatorVersion = EditScore.evaluatorVersion
        self.candidates = candidates
        self.winnerPlan = winnerPlan
        self.winnerScore = winnerScore
        self.refinements = refinements
        self.gateFailures = gateFailures
        self.stopReason = stopReason
        self.export = export
        self.outputPath = outputPath
        self.fileSizeBytes = fileSizeBytes
        self.musicStructure = musicStructure
        self.deliveryCheck = deliveryCheck
    }

    // One report needs the outcome, brief, beats, and export facts together;
    // splitting it into a builder would only add indirection.
    // swiftlint:disable:next function_parameter_count
    public static func make(
        outcome: AutoCutOutcome,
        brief: CreativeBrief,
        beats: BeatGrid,
        export: ExportProbeResult?,
        outputPath: String?,
        fileSizeBytes: Int?,
        musicStructure: MusicStructure? = nil,
        deliveryCheck: DeliveryCheckReport? = nil
    ) -> AutoCutReport {
        let candidates = outcome.candidates.map {
            CandidateReport(
                name: $0.plan.name,
                rank: $0.rank,
                shotCount: $0.score.shotCount,
                score: $0.score
            )
        }
        return AutoCutReport(
            brief: brief,
            bpm: beats.bpm,
            beatCount: beats.beats.count,
            candidates: candidates,
            winnerPlan: outcome.winner.plan,
            winnerScore: outcome.winner.score,
            refinements: outcome.refinements,
            gateFailures: outcome.gateFailures,
            export: export,
            outputPath: outputPath,
            fileSizeBytes: fileSizeBytes,
            musicStructure: musicStructure,
            deliveryCheck: deliveryCheck,
            stopReason: outcome.stopReason
        )
    }

    private enum CodingKeys: String, CodingKey {
        case brief
        case bpm
        case beatCount = "beat_count"
        case evaluatorVersion = "evaluator_version"
        case candidates
        case winnerPlan = "winner_plan"
        case winnerScore = "winner_score"
        case refinements
        case gateFailures = "gate_failures"
        case stopReason = "stop_reason"
        case export
        case outputPath = "output_path"
        case fileSizeBytes = "file_size_bytes"
        case musicStructure = "music_structure"
        case deliveryCheck = "delivery_check"
    }
}
