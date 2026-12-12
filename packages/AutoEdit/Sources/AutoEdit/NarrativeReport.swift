import Foundation
import TimelineCore

/// Machine-readable record of one narrative auto-cut run.
public struct NarrativeReport: Codable, Sendable {
    public let title: String
    public let talkAssetID: AssetID
    public let plan: NarrativePlan
    public let score: NarrativeScore
    public let gates: NarrativeGates
    public let gateFailures: [String]
    public let export: ExportProbeResult?
    public let outputPath: String?
    public let fileSizeBytes: Int?

    public init(
        title: String,
        talkAssetID: AssetID,
        plan: NarrativePlan,
        score: NarrativeScore,
        gates: NarrativeGates,
        gateFailures: [String],
        export: ExportProbeResult?,
        outputPath: String?,
        fileSizeBytes: Int?
    ) {
        self.title = title
        self.talkAssetID = talkAssetID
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
        case talkAssetID = "talk_asset_id"
        case plan
        case score
        case gates
        case gateFailures = "gate_failures"
        case export
        case outputPath = "output_path"
        case fileSizeBytes = "file_size_bytes"
    }
}
