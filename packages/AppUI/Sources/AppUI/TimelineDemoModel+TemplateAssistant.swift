import AutoEdit
import CoreGraphics
import EditTools
import Foundation
import ImageIO
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// All imported media with durations. Photos carry pixel size so template
    /// compile can fill the frame.
    var assistantTemplateAssets: [MediaAsset] {
        var assets: [MediaAsset] = assetURLs.compactMap { assetID, url in
            guard let duration = assetDurations[assetID], duration > .zero else {
                return nil
            }
            let kind = assetKinds[assetID] ?? .video
            return MediaAsset(
                id: assetID,
                url: url,
                duration: duration,
                displayName: url.lastPathComponent,
                kind: kind == .image ? .image : .video,
                pixelSize: kind == .image ? Self.imagePixelSize(url) : nil
            )
        }
        for (assetID, url) in musicAssets {
            guard let duration = musicDurations[assetID] else { continue }
            assets.append(
                MediaAsset(
                    id: assetID,
                    url: url,
                    duration: duration,
                    displayName: url.lastPathComponent,
                    kind: .audio
                )
            )
        }
        return assets
    }

    public var talkAssetChoices: [(id: AssetID, name: String)] {
        assetURLs.compactMap { assetID, url in
            guard assetKinds[assetID] == .video,
                  !Self.isAudioFile(url) else { return nil }
            return (assetID, url.lastPathComponent)
        }
        .sorted { $0.name < $1.name }
    }

    public var musicAssetChoices: [(id: AssetID, name: String)] {
        musicAssets.map { (id: $0.key, name: $0.value.lastPathComponent) }
            .sorted { $0.name < $1.name }
    }

    public nonisolated static func isAudioFile(_ url: URL) -> Bool {
        ["m4a", "mp3", "wav", "aiff", "aif", "aac", "flac"]
            .contains(url.pathExtension.lowercased())
    }

    public func generateTemplateAssistant(
        _ request: TemplateAssistantRequest
    ) async {
        assistantError = nil
        templateCandidate = nil
        assistantStage = "准备素材…"
        let assets = assistantTemplateAssets
        guard !assets.isEmpty else {
            assistantStage = nil
            assistantError = "先导入口播、照片或相机视频，再生成。"
            return
        }
        guard let target = EditTime.time(
            seconds: request.targetSeconds,
            denominator: 1000
        ) else {
            assistantStage = nil
            assistantError = "目标时长无效。"
            return
        }
        do {
            let catalog = try MediaCatalog(assets: assets)
            let candidate = try await Self.buildTemplateCandidate(
                request,
                target: target,
                catalog: catalog,
                frameRate: project.frameRate,
                stage: { [weak self] text in
                    Task { @MainActor in self?.assistantStage = text }
                }
            )
            templateCandidate = candidate
            assistantStage = nil
            if candidate.gateFailures.isEmpty {
                succeed("模板初剪已生成：\(candidate.summary)。")
            } else {
                assistantError = candidate.gateFailures.joined(separator: "；")
            }
        } catch {
            assistantStage = nil
            assistantError = String(describing: error)
        }
    }

    public func applyTemplateCandidate() {
        guard let candidate = templateCandidate else { return }
        if installGenerated(
            sequence: candidate.sequence,
            assets: candidate.assets,
            durations: candidate.durations,
            label: candidate.plan.title
        ) {
            templateCandidate = nil
        }
    }

    public func appendTemplateGenerationReply() {
        if let candidate = templateCandidate {
            appendAssistantMessage(
                .assistant,
                "模板初剪「\(candidate.plan.title)」：\(candidate.summary)。"
                    + (candidate.plan.warnings.isEmpty
                        ? "预览后可以应用。"
                        : "提示：" + candidate.plan.warnings.joined(separator: "；"))
            )
        } else if let error = assistantError {
            appendAssistantMessage(.assistant, "这次没有生成成功：\(error)")
        } else {
            appendAssistantMessage(.assistant, "没有产生候选，检查一下素材和口播选择。")
        }
    }

    private struct TemplateBuildContext {
        let request: TemplateAssistantRequest
        let target: RationalTime
        let catalog: MediaCatalog
        let frameRate: RationalTime
        let stage: @Sendable (String) -> Void
    }

    private nonisolated static func buildTemplateCandidate(
        _ request: TemplateAssistantRequest,
        target: RationalTime,
        catalog: MediaCatalog,
        frameRate: RationalTime,
        stage: @escaping @Sendable (String) -> Void
    ) async throws -> TemplateAssistantCandidate {
        let context = TemplateBuildContext(
            request: request,
            target: target,
            catalog: catalog,
            frameRate: frameRate,
            stage: stage
        )
        return try await Task.detached(priority: .userInitiated) {
            guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
                throw SemanticSidecarError.repoNotFound
            }
            var beats: BeatGrid?
            if let musicID = context.request.musicAssetID,
               let music = context.catalog.asset(musicID) {
                stage("分析音乐节拍…")
                beats = try? await BeatAnalyzer().analyze(url: music.url)
            }
            if context.request.template.needsNarration {
                return try reviewCandidate(
                    context: context,
                    repoRoot: repoRoot
                )
            }
            return try finishTemplate(
                context: context,
                analysis: nil,
                beats: beats,
                search: { _ in [] }
            )
        }.value
    }

    private nonisolated static func reviewCandidate(
        context: TemplateBuildContext,
        repoRoot: URL
    ) throws -> TemplateAssistantCandidate {
        guard let talkID = context.request.talkAssetID,
              let talk = context.catalog.asset(talkID) else {
            throw AssistantError.missingTalk
        }
        context.stage("分析口播与素材…")
        let sidecar = SemanticSidecar(repoRoot: repoRoot)
        try sidecar.start()
        do {
            let client = try sidecar.client()
            let analysis = try client.analyze(
                assetID: talkID,
                path: talk.url,
                transcribe: true,
                embed: false
            )
            for asset in context.catalog.assets {
                guard asset.id != talkID,
                      asset.id != context.request.musicAssetID else {
                    continue
                }
                _ = try client.analyze(
                    assetID: asset.id,
                    path: asset.url,
                    transcribe: false,
                    embed: true
                )
            }
            let candidate = try finishTemplate(
                context: context,
                analysis: analysis,
                beats: nil,
                search: { query in
                    try client.search(query: query, topK: 12)
                }
            )
            sidecar.stop()
            return candidate
        } catch {
            sidecar.stop()
            throw error
        }
    }

    private nonisolated static func finishTemplate(
        context: TemplateBuildContext,
        analysis: SemanticAnalysis?,
        beats: BeatGrid?,
        search: @escaping (String) throws -> [SemanticMatch]
    ) throws -> TemplateAssistantCandidate {
        context.stage("规划镜头与文字…")
        let plan = try TemplatePlanner().plan(
            request: TemplateRequest(
                title: context.request.title,
                template: context.request.template,
                hostName: context.request.hostName,
                style: context.request.style,
                pacing: context.request.pacing,
                targetDuration: context.target,
                musicAssetID: context.request.musicAssetID,
                typewriterTitle: context.request.typewriterTitle,
                tagline: context.request.tagline,
                subtitles: context.request.subtitles,
                duckMusic: context.request.duckMusic
            ),
            analysis: analysis,
            catalog: context.catalog,
            beats: beats,
            search: search
        )
        context.stage("编译与评分…")
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: context.catalog,
            frameRate: context.frameRate
        )
        let score = TemplateEvaluator.evaluate(plan: plan)
        return TemplateAssistantCandidate(
            plan: plan,
            sequence: compiled.sequence,
            score: score,
            assets: compiled.assets,
            durations: compiled.durations,
            gateFailures: TemplateGates.standard.failures(for: score)
        )
    }

    private nonisolated static func imagePixelSize(_ url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source,
                  0,
                  nil
              ) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber else {
            return nil
        }
        return CGSize(width: width.doubleValue, height: height.doubleValue)
    }
}
