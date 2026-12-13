import AutoEdit
import EditTools
import Foundation
import TimelineCore

/// Machine-readable trace of one instruction-driven agent run. The timeline
/// itself lives in the `.mnle`; this file records why it changed.
struct AgentTraceReport: Codable {
    struct Candidate: Codable {
        let rank: Double
        let summary: String
        let timelineVersion: Int
        let totalTokens: Int
        let tools: [String]
        let findings: [String]
        let didReachLimit: Bool
        let reviewRounds: Int
    }

    struct Review: Codable {
        let summary: String
        let needsRevision: Bool
        let structuralFindings: [String]
        let verdict: String?
        let score: Int?
        let issues: [String]
        let suggestions: [String]
        let frames: [String]
    }

    let instruction: String
    let summary: String
    let provider: String
    let model: String
    let candidates: [Candidate]
    let usage: AgentUsage
    let findings: [EditFinding]
    let score: EditScore?
    let review: Review?
    let export: ExportProbeResult?
    let outputPath: String
    let projectPath: String
    let fileSizeBytes: Int
    let passed: Bool

    private enum CodingKeys: String, CodingKey {
        case instruction
        case summary
        case provider
        case model
        case candidates
        case usage
        case findings
        case score
        case review
        case export
        case outputPath = "output_path"
        case projectPath = "project_path"
        case fileSizeBytes = "file_size_bytes"
        case passed
    }

}

extension AgentTraceReport.Candidate {
    init(outcome: EditAgentOutcome) {
        self.init(
            rank: outcome.rank,
            summary: outcome.summary,
            timelineVersion: outcome.timelineVersion,
            totalTokens: outcome.usage.totalTokens,
            tools: outcome.steps.flatMap(\.calls).map(\.tool),
            findings: outcome.findings.map { "\($0.code.rawValue): \($0.message)" },
            didReachLimit: outcome.didReachLimit,
            reviewRounds: outcome.reviewRounds
        )
    }
}

extension AgentTraceReport.Review {
    init(report: DraftReviewReport) {
        self.init(
            summary: report.summary,
            needsRevision: report.needsRevision,
            structuralFindings: report.findings.map {
                "\($0.code.rawValue): \($0.message)"
            },
            verdict: report.critique?.verdict.rawValue,
            score: report.critique?.score,
            issues: report.critique?.issues ?? [],
            suggestions: report.critique?.suggestions ?? [],
            frames: report.frames.map(\.path)
        )
    }
}
