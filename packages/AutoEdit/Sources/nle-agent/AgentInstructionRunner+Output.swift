import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

// Delivery, review, and reporting are split from the agent loop so each piece
// stays small and the failure point is obvious in the trace.
extension AgentInstructionRunner {
    struct Delivery {
        let probe: ExportProbeResult
        let fileSizeBytes: Int
    }

    @MainActor
    static func review(
        best: EditAgentOutcome,
        context: Context
    ) async throws -> DraftReviewReport? {
        guard context.options.reviewFrames > 0 else { return nil }
        let base = context.options.outputURL.deletingPathExtension()
        let directory = base
            .deletingLastPathComponent()
            .appendingPathComponent(base.lastPathComponent + "-review-frames")
        let service = CloudDraftCritiqueService(
            client: context.client,
            provider: context.settings,
            apiKey: context.key
        )
        return try await DraftReviewPipeline.review(
            DraftReviewRequest(
                project: best.project,
                sequenceID: best.sequenceID,
                assets: context.assetURLs,
                settings: try RenderSettings(
                    width: 960,
                    height: 540,
                    frameRate: context.frameRate
                ),
                frameRate: context.frameRate,
                aspectRatio: 16.0 / 9.0,
                style: context.options.style,
                pacing: context.options.pacing,
                maximumFrames: context.options.reviewFrames,
                directory: directory,
                critiqueService: service
            )
        )
    }

    @MainActor
    static func deliver(
        best: EditAgentOutcome,
        context: Context
    ) async throws -> Delivery {
        guard let sequence = best.project.sequences.first(
            where: { $0.id == best.sequenceID }
        ) else {
            throw RunError.missingSequence
        }
        let document = ProjectDocument(
            project: best.project,
            assetURLs: context.assetURLs
        )
        try ProjectDocumentStore.save(
            document,
            to: context.options.projectURL
        )
        print("工程 \(context.options.projectURL.path)")
        let plan = try CompositionPlan.make(sequence: sequence, in: best.project)
        let settings = try ExportSettings(
            codec: .h264,
            width: 1920,
            height: 1080,
            frameRate: context.frameRate,
            outputURL: context.options.outputURL
        )
        let result = try await SequenceExporter().export(
            plan: plan,
            assets: context.assetURLs,
            settings: settings
        )
        let probe = try await ExportProbe.probe(
            url: context.options.outputURL,
            expectedDuration: sequence.duration,
            plan: plan,
            assets: context.assetURLs,
            settings: settings.renderSettings
        )
        print(
            "导出 \(result.url.path) (\(result.width)x\(result.height),"
                + " \(result.fileSize) bytes)"
        )
        return Delivery(probe: probe, fileSizeBytes: Int(result.fileSize))
    }

    struct RunResult {
        let outcomes: [EditAgentOutcome]
        let best: EditAgentOutcome
        let review: DraftReviewReport?
        let delivery: Delivery
    }

    static func makeReport(
        instruction: String,
        context: Context,
        result: RunResult
    ) -> AgentTraceReport {
        let best = result.best
        let delivery = result.delivery
        let passed = delivery.probe.passed && best.score?.technicalPass != false
        return AgentTraceReport(
            instruction: instruction,
            summary: best.summary,
            provider: context.options.provider.rawValue,
            model: context.options.model,
            candidates: result.outcomes.map(AgentTraceReport.Candidate.init),
            usage: best.usage,
            findings: best.findings,
            score: best.score,
            review: result.review.map(AgentTraceReport.Review.init),
            export: delivery.probe,
            outputPath: context.options.outputURL.path,
            projectPath: context.options.projectURL.path,
            fileSizeBytes: delivery.fileSizeBytes,
            passed: passed
        )
    }

    static func printOutcomes(
        _ outcomes: [EditAgentOutcome],
        best: EditAgentOutcome
    ) {
        if outcomes.count > 1 {
            for (index, outcome) in outcomes.enumerated() {
                print(
                    String(
                        format: "候选 %d · rank %.3f · %d tokens · %d 步",
                        index + 1,
                        outcome.rank,
                        outcome.usage.totalTokens,
                        outcome.steps.count
                    )
                )
            }
        }
        print("摘要：\(best.summary)")
        print(
            "token：\(best.usage.promptTokens) + \(best.usage.completionTokens)"
                + " = \(best.usage.totalTokens)"
        )
        if best.didReachLimit {
            print("注意：达到轮次上限，编辑可能未完成。")
        }
        for finding in best.findings {
            print("  [\(finding.severity.rawValue)] \(finding.code.rawValue): \(finding.message)")
        }
    }

    static func write(_ report: AgentTraceReport, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}
