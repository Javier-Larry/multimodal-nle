import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

enum TemplateRunError: Error, Equatable, Sendable {
    case repoNotFound
    case missingTalk
    case missingMusic
}

enum TemplateRunner {
    struct Planned {
        let plan: TemplatePlan
        let compiled: CompiledTemplate
        let score: TemplateScore
        let failures: [String]
    }

    struct Delivered {
        let probe: ExportProbeResult
        let fileSizeBytes: Int
    }

    @MainActor
    static func run(_ options: TemplateOptions) async throws -> Int32 {
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            throw TemplateRunError.repoNotFound
        }
        var urls = options.assetURLs
        if let talk = options.talkURL { urls.append(talk) }
        if let music = options.musicURL { urls.append(music) }
        let catalog = try await MediaCatalog.load(urls: urls)
        let musicID = options.musicURL.flatMap { url in
            catalog.assets.first { $0.url == url }?.id
        }
        let planned = try await plan(
            options: options,
            catalog: catalog,
            musicID: musicID,
            repoRoot: repoRoot
        )
        printSummary(planned)
        let delivered = try await deliver(
            compiled: planned.compiled,
            options: options
        )
        printProbe(delivered.probe)
        let report = TemplateRunReport(
            title: options.title,
            template: planned.plan.template,
            plan: planned.plan,
            score: planned.score,
            gates: .standard,
            gateFailures: planned.failures,
            export: delivered.probe,
            outputPath: options.outputURL.path,
            fileSizeBytes: delivered.fileSizeBytes
        )
        try writeReport(report, to: options.reportURL)
        print("报告 \(options.reportURL.path)")
        return planned.failures.isEmpty && delivered.probe.passed ? 0 : 1
    }

    private static func plan(
        options: TemplateOptions,
        catalog: MediaCatalog,
        musicID: AssetID?,
        repoRoot: URL
    ) async throws -> Planned {
        let request = TemplateRequest(
            title: options.title,
            template: options.template,
            hostName: options.hostName,
            style: options.style,
            pacing: options.pacing,
            targetDuration: options.targetDuration,
            musicAssetID: musicID,
            typewriterTitle: options.typewriterTitle,
            tagline: options.tagline,
            subtitles: options.subtitles,
            duckMusic: options.duckMusic
        )
        var musicStructure: MusicStructure?
        if let musicURL = options.musicURL {
            musicStructure = try? await MusicStructureAnalyzer().analyze(url: musicURL)
        }
        let plan: TemplatePlan
        switch options.template {
        case .review, .tutorial, .interview:
            plan = try await reviewPlan(
                request: request,
                options: options,
                catalog: catalog,
                repoRoot: repoRoot,
                musicStructure: musicStructure
            )
        case .vlog, .promo:
            plan = try await vlogPlan(
                request: request,
                options: options,
                catalog: catalog,
                musicStructure: musicStructure
            )
        }
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: catalog,
            frameRate: options.frameRate
        )
        let score = TemplateEvaluator.evaluate(plan: plan)
        return Planned(
            plan: plan,
            compiled: compiled,
            score: score,
            failures: TemplateGates.standard.failures(for: score)
        )
    }

    private static func reviewPlan(
        request: TemplateRequest,
        options: TemplateOptions,
        catalog: MediaCatalog,
        repoRoot: URL,
        musicStructure: MusicStructure?
    ) async throws -> TemplatePlan {
        guard let talkURL = options.talkURL,
              let talk = catalog.assets.first(where: { $0.url == talkURL }) else {
            throw TemplateRunError.missingTalk
        }
        let sidecar = SemanticSidecar(repoRoot: repoRoot)
        try sidecar.start()
        defer { sidecar.stop() }
        let client = try sidecar.client()
        let analysis = try client.analyze(
            assetID: talk.id,
            path: talkURL,
            transcribe: true,
            embed: false
        )
        print(
            String(
                format: "转写 %d 段 · %.1fs",
                analysis.transcript.count,
                analysis.duration
            )
        )
        for asset in catalog.assets {
            guard asset.id != talk.id,
                  asset.id != request.musicAssetID else {
                continue
            }
            let result = try client.analyze(
                assetID: asset.id,
                path: asset.url,
                transcribe: false,
                embed: true
            )
            print("素材 \(asset.displayName) · \(result.embeddedScenes) 镜")
        }
        return try TemplatePlanner().plan(
            request: request,
            analysis: analysis,
            catalog: catalog,
            beats: nil,
            musicStructure: musicStructure,
            search: { query in
                try client.search(query: query, topK: 12)
            }
        )
    }

    private static func vlogPlan(
        request: TemplateRequest,
        options: TemplateOptions,
        catalog: MediaCatalog,
        musicStructure: MusicStructure?
    ) async throws -> TemplatePlan {
        var beats: BeatGrid?
        if let musicURL = options.musicURL {
            beats = try await BeatAnalyzer().analyze(url: musicURL)
        }
        return try TemplatePlanner().plan(
            request: request,
            analysis: nil,
            catalog: catalog,
            beats: beats,
            musicStructure: musicStructure,
            search: { _ in [] }
        )
    }
}
