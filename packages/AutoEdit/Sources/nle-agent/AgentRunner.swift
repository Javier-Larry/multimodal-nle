import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

enum AgentRunError: Error, Equatable, Sendable {
    case repoNotFound
    case missingKey(String)
}

enum AgentRunner {
    struct Outcome {
        let plan: EditPlan
        let provider: String
        let model: String
        let storyboardFrames: Int
    }

    struct Evaluation {
        let compiled: CompiledEdit
        let score: EditScore
        let failures: [String]
    }

    struct Delivered {
        let probe: ExportProbeResult
        let fileSizeBytes: Int
    }

    @MainActor
    static func run(_ options: AgentOptions) async throws -> Int32 {
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            throw AgentRunError.repoNotFound
        }
        let urls = options.assetURLs + (options.musicURL.map { [$0] } ?? [])
        let catalog = try await MediaCatalog.load(urls: urls)
        let musicID = options.musicURL.flatMap { url in
            catalog.assets.first(where: { $0.url == url })?.id
        }
        let brief = try CreativeBrief(
            title: options.title,
            style: options.style,
            pacing: options.pacing,
            musicAssetID: musicID,
            targetDuration: options.targetDuration,
            platform: .horizontal16x9
        )
        let outcome = try await makeOutcome(
            options: options,
            catalog: catalog,
            musicID: musicID,
            brief: brief,
            repoRoot: repoRoot
        )
        let evaluation = try evaluate(
            outcome: outcome,
            catalog: catalog,
            options: options
        )
        printSummary(outcome: outcome, evaluation: evaluation)
        let delivered = try await deliver(
            compiled: evaluation.compiled,
            options: options
        )
        printProbe(delivered.probe)
        let report = AgentRunReport(
            title: options.title,
            provider: outcome.provider,
            model: outcome.model,
            storyboardFrames: outcome.storyboardFrames,
            plan: outcome.plan,
            score: evaluation.score,
            gates: gates,
            gateFailures: evaluation.failures,
            export: delivered.probe,
            outputPath: options.outputURL.path,
            fileSizeBytes: delivered.fileSizeBytes
        )
        try writeReport(report, to: options.reportURL)
        print("报告 \(options.reportURL.path)")
        return evaluation.failures.isEmpty && delivered.probe.passed ? 0 : 1
    }

    private static var gates: EditScoreGates {
        EditScoreGates(
            minimumBeatAlignment: 0,
            minimumPacingFit: 0.55,
            requireTechnicalPass: true,
            requireBeatAlignment: false
        )
    }

    private static func makeOutcome(
        options: AgentOptions,
        catalog: MediaCatalog,
        musicID: AssetID?,
        brief: CreativeBrief,
        repoRoot: URL
    ) async throws -> Outcome {
        if options.provider == .local {
            return try await localOutcome(
                options: options,
                catalog: catalog,
                musicID: musicID,
                repoRoot: repoRoot
            )
        }
        return try await cloudOutcome(
            options: options,
            catalog: catalog,
            brief: brief,
            repoRoot: repoRoot
        )
    }

    private static func evaluate(
        outcome: Outcome,
        catalog: MediaCatalog,
        options: AgentOptions
    ) throws -> Evaluation {
        let compiled = try EditPlanCompiler.compile(
            plan: outcome.plan,
            catalog: catalog,
            frameRate: options.frameRate
        )
        let score = StructuralEvaluator.evaluate(
            sequence: compiled.sequence,
            context: EditScoreContext(
                style: options.style,
                pacing: options.pacing,
                frameRate: options.frameRate,
                beats: nil
            )
        )
        return Evaluation(
            compiled: compiled,
            score: score,
            failures: gates.failures(for: score)
        )
    }

    private static func printSummary(
        outcome: Outcome,
        evaluation: Evaluation
    ) {
        print(
            "规划：\(outcome.provider) · \(outcome.model)"
                + " · storyboard \(outcome.storyboardFrames)"
        )
        print(
            String(
                format: "计划 %d 镜 · %.1fs · pacing %.2f",
                evaluation.score.shotCount,
                EditTime.seconds(outcome.plan.targetDuration),
                evaluation.score.pacingFit
            )
        )
        if evaluation.failures.isEmpty {
            print("结构 gate：通过")
        } else {
            print("结构 gate：未通过 · \(evaluation.failures.joined(separator: "；"))")
        }
    }

    private static func localOutcome(
        options: AgentOptions,
        catalog: MediaCatalog,
        musicID: AssetID?,
        repoRoot: URL
    ) async throws -> Outcome {
        let sidecar = SemanticSidecar(repoRoot: repoRoot)
        try sidecar.start()
        defer { sidecar.stop() }
        let client = try sidecar.client()
        let excluded = musicID.map { [$0] } ?? []
        for asset in catalog.assets where !excluded.contains(asset.id) {
            let analysis = try client.analyze(
                assetID: asset.id,
                path: asset.url,
                transcribe: false,
                embed: true
            )
            print("场景 \(asset.displayName) · \(analysis.embeddedScenes) 个")
        }
        let plan = try ThemeMontagePlanner().plan(
            request: ThemeMontageRequest(
                title: options.title,
                theme: options.theme,
                targetDuration: options.targetDuration,
                style: options.style,
                pacing: options.pacing,
                musicAssetID: musicID,
                excludedAssetIDs: excluded
            ),
            catalog: catalog,
            search: { query in
                try client.search(query: query, topK: 16, excluding: excluded)
            }
        )
        return Outcome(
            plan: plan,
            provider: "local",
            model: "chinese-clip-theme",
            storyboardFrames: 0
        )
    }

    private static func cloudOutcome(
        options: AgentOptions,
        catalog: MediaCatalog,
        brief: CreativeBrief,
        repoRoot: URL
    ) async throws -> Outcome {
        let key = (ProcessInfo.processInfo.environment[options.apiKeyEnv] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if options.provider.needsKey, key.isEmpty {
            throw AgentRunError.missingKey(options.apiKeyEnv)
        }
        let media = catalog.assets.map { asset in
            LLMMediaInput(
                assetID: asset.id.description,
                path: asset.url.path,
                durationSeconds: EditTime.seconds(asset.duration),
                label: asset.displayName
            )
        }
        let settings = LLMProviderSettings(
            kind: options.provider,
            model: options.model,
            baseURL: options.baseURL,
            includeImages: options.storyboardFrames > 0
        )
        let sidecar = AgentSidecar(repoRoot: repoRoot)
        try sidecar.start()
        defer { sidecar.stop() }
        let client = try sidecar.client()
        let result = try client.plan(
            brief: brief,
            media: media,
            provider: settings,
            apiKey: key,
            maxStoryboardFrames: options.storyboardFrames
        )
        let plan = try LLMPlanCompiler.compile(
            result,
            targetDuration: brief.targetDuration,
            catalog: catalog,
            frameRate: options.frameRate
        )
        return Outcome(
            plan: plan,
            provider: result.provider,
            model: result.model,
            storyboardFrames: result.storyboardFrames
        )
    }
}
