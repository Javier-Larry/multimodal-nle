import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Runs the narrative pipeline: sidecar analysis, planning, export, report.
enum NarrativeRunner {
    private struct Delivered {
        let probe: ExportProbeResult
        let fileSizeBytes: Int
    }

    private struct PlanOutcome {
        let plan: NarrativePlan
        let compiled: CompiledNarrative
        let score: NarrativeScore
        let failures: [String]
    }

    @MainActor
    static func run(_ options: NarrativeOptions) async throws -> Int32 {
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            throw SemanticSidecarError.repoNotFound
        }
        let catalog = try await MediaCatalog.load(
            urls: [options.talkURL] + options.brollURLs
        )
        guard let talk = catalog.assets.first(
            where: { $0.url == options.talkURL }
        ) else {
            throw NarrativeError.unknownAsset(options.talkURL.path)
        }
        print(
            "口播 \(talk.displayName) · B-roll \(options.brollURLs.count) 个"
        )

        let sidecar = SemanticSidecar(repoRoot: repoRoot)
        try sidecar.start()
        defer { sidecar.stop() }
        let client = try sidecar.client()
        let analysis = try analyzeAssets(
            client: client,
            catalog: catalog,
            options: options
        )
        let outcome = try makePlan(
            client: client,
            catalog: catalog,
            options: options,
            talk: talk,
            analysis: analysis
        )
        printPlan(
            plan: outcome.plan,
            score: outcome.score,
            failures: outcome.failures
        )
        let delivered = try await deliver(
            compiled: outcome.compiled,
            options: options
        )
        printProbe(delivered.probe)
        return try finish(
            options: options,
            talk: talk,
            outcome: outcome,
            delivered: delivered
        )
    }

    private static func analyzeAssets(
        client: SemanticClient,
        catalog: MediaCatalog,
        options: NarrativeOptions
    ) throws -> SemanticAnalysis {
        guard let talk = catalog.assets.first(
            where: { $0.url == options.talkURL }
        ) else {
            throw NarrativeError.unknownAsset(options.talkURL.path)
        }
        let analysis = try client.analyze(
            assetID: talk.id,
            path: options.talkURL,
            transcribe: true,
            embed: false
        )
        print(
            String(
                format: "转写 %d 段 · %.1fs · %@",
                analysis.transcript.count,
                analysis.duration,
                analysis.whisperModel ?? "whisper"
            )
        )
        for url in options.brollURLs {
            guard let asset = catalog.assets.first(
                where: { $0.url == url }
            ) else {
                continue
            }
            let result = try client.analyze(
                assetID: asset.id,
                path: url,
                transcribe: false,
                embed: true
            )
            print(
                "场景 \(asset.displayName) · \(result.embeddedScenes) 个"
                    + " · \(result.embedModel ?? "-")"
            )
        }
        return analysis
    }

    private static func makePlan(
        client: SemanticClient,
        catalog: MediaCatalog,
        options: NarrativeOptions,
        talk: MediaAsset,
        analysis: SemanticAnalysis
    ) throws -> PlanOutcome {
        let plan = try NarrativePlanner().plan(
            request: NarrativePlanningRequest(
                title: options.title,
                talkAssetID: talk.id,
                analysis: analysis,
                targetDuration: options.targetDuration
            ),
            catalog: catalog,
            search: { query in
                try client.search(
                    query: query,
                    topK: 5,
                    excluding: [talk.id]
                )
            }
        )
        let score = NarrativeEvaluator.evaluate(plan: plan)
        let failures = NarrativeGates.narrative.failures(for: score)
        let compiled = try NarrativeCompiler.compile(
            plan: plan,
            catalog: catalog,
            frameRate: options.frameRate
        )
        return PlanOutcome(
            plan: plan,
            compiled: compiled,
            score: score,
            failures: failures
        )
    }

    @MainActor
    private static func deliver(
        compiled: CompiledNarrative,
        options: NarrativeOptions
    ) async throws -> Delivered {
        let document = ProjectDocument(
            project: compiled.project,
            assetURLs: compiled.assets,
            durations: compiled.durations
        )
        try ProjectDocumentStore.save(document, to: options.projectURL)
        print("工程 \(options.projectURL.path)")

        let plan = try CompositionPlan.make(
            sequence: compiled.sequence,
            in: compiled.project
        )
        let settings = try ExportSettings(
            codec: .h264,
            width: 1920,
            height: 1080,
            frameRate: options.frameRate,
            outputURL: options.outputURL
        )
        let result = try await SequenceExporter().export(
            plan: plan,
            assets: compiled.assets,
            settings: settings
        )
        print(
            "导出 \(result.url.path) (\(result.width)x\(result.height),"
                + " \(result.fileSize) bytes)"
        )
        let renderSettings = try RenderSettings(
            width: 1920,
            height: 1080,
            frameRate: options.frameRate
        )
        let probe = try await ExportProbe.probe(
            url: options.outputURL,
            expectedDuration: compiled.plan.totalDuration,
            plan: plan,
            assets: compiled.assets,
            settings: renderSettings
        )
        return Delivered(probe: probe, fileSizeBytes: Int(result.fileSize))
    }

    private static func finish(
        options: NarrativeOptions,
        talk: MediaAsset,
        outcome: PlanOutcome,
        delivered: Delivered
    ) throws -> Int32 {
        let report = NarrativeReport(
            title: options.title,
            talkAssetID: talk.id,
            plan: outcome.plan,
            score: outcome.score,
            gates: .narrative,
            gateFailures: outcome.failures,
            export: delivered.probe,
            outputPath: options.outputURL.path,
            fileSizeBytes: delivered.fileSizeBytes
        )
        try writeReport(report, to: options.reportURL)
        print("报告 \(options.reportURL.path)")
        return outcome.failures.isEmpty && delivered.probe.passed ? 0 : 1
    }
}
