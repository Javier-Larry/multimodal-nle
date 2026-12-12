import EditTools
import Foundation

public struct TemplateRunReport: Codable, Sendable {
    public let title: String
    public let template: EditTemplateKind
    public let plan: TemplatePlan
    public let score: TemplateScore
    public let gates: TemplateGates
    public let gateFailures: [String]
    public let export: ExportProbeResult?
    public let outputPath: String?
    public let fileSizeBytes: Int?

    public init(
        title: String,
        template: EditTemplateKind,
        plan: TemplatePlan,
        score: TemplateScore,
        gates: TemplateGates,
        gateFailures: [String],
        export: ExportProbeResult?,
        outputPath: String?,
        fileSizeBytes: Int?
    ) {
        self.title = title
        self.template = template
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
        case template
        case plan
        case score
        case gates
        case gateFailures = "gate_failures"
        case export
        case outputPath = "output_path"
        case fileSizeBytes = "file_size_bytes"
    }
}
