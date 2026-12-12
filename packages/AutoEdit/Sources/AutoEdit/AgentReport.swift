import EditTools
import Foundation
import TimelineCore

/// Machine-readable record of one P3 planner run (local theme or cloud LLM).
public struct AgentRunReport: Codable, Sendable {
    public let title: String
    public let provider: String
    public let model: String
    public let storyboardFrames: Int
    public let plan: EditPlan
    public let score: EditScore
    public let gates: EditScoreGates
    public let gateFailures: [String]
    public let export: ExportProbeResult?
    public let outputPath: String?
    public let fileSizeBytes: Int?

    public init(
        title: String,
        provider: String,
        model: String,
        storyboardFrames: Int,
        plan: EditPlan,
        score: EditScore,
        gates: EditScoreGates,
        gateFailures: [String],
        export: ExportProbeResult?,
        outputPath: String?,
        fileSizeBytes: Int?
    ) {
        self.title = title
        self.provider = provider
        self.model = model
        self.storyboardFrames = storyboardFrames
        self.plan = plan
        self.score = score
        self.gates = gates
        self.gateFailures = gateFailures
        self.export = export
        self.outputPath = outputPath
        self.fileSizeBytes = fileSizeBytes
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case provider
        case model
        case storyboardFrames = "storyboard_frames"
        case plan
        case score
        case gates
        case gateFailures = "gate_failures"
        case export
        case outputPath = "output_path"
        case fileSizeBytes = "file_size_bytes"
    }
}
