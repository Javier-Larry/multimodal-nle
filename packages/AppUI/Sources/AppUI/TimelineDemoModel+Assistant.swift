import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

enum AssistantError: LocalizedError, Equatable {
    case missingKey
    case missingTalk
    case cloudDisabled

    var errorDescription: String? {
        switch self {
        case .missingKey:
            "请先连接 DeepSeek 并填入 API key。"
        case .missingTalk:
            "这个模板需要先选择一段口播素材。"
        case .cloudDisabled:
            "还没有连接 DeepSeek：请先在 AI 模型设置里验证 API key。"
        }
    }
}

private struct AssistantCutContext {
    let request: AssistantRequest
    let target: RationalTime
    let catalog: MediaCatalog
    let frameRate: RationalTime
    let repoRoot: URL
    let stage: @Sendable (String) -> Void
}

extension TimelineDemoModel {
    /// Media that can be planned from: imported video files with a duration.
    var assistantMediaAssets: [MediaAsset] {
        assetURLs.compactMap { assetID, url in
            guard assetKinds[assetID] == .video,
                  let duration = assetDurations[assetID],
                  duration > .zero else {
                return nil
            }
            return MediaAsset(
                id: assetID,
                url: url,
                duration: duration,
                displayName: url.lastPathComponent
            )
        }
    }

    public func generateAssistant(_ request: AssistantRequest) async {
        assistantError = nil
        assistantCandidate = nil
        assistantStage = "准备素材…"
        let assets = assistantMediaAssets
        guard !assets.isEmpty else {
            assistantStage = nil
            assistantError = "先导入视频素材，再生成剪辑。"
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
            let candidate = try await Self.makeCandidate(
                request,
                target: target,
                catalog: catalog,
                frameRate: project.frameRate,
                stage: { [weak self] text in
                    Task { @MainActor in self?.assistantStage = text }
                }
            )
            assistantCandidate = candidate
            assistantStage = nil
            if candidate.gateFailures.isEmpty {
                succeed("已生成 \(candidate.summary)，预览后应用。")
            } else {
                assistantError = candidate.gateFailures.joined(separator: "；")
            }
        } catch {
            assistantStage = nil
            assistantError = String(describing: error)
        }
    }

    public func appendAssistantMessage(
        _ role: AssistantChatMessage.Role,
        _ text: String
    ) {
        assistantMessages.append(
            AssistantChatMessage(role: role, text: text)
        )
    }

    public func appendAssistantGenerationReply() {
        if let candidate = assistantCandidate {
            appendAssistantMessage(
                .assistant,
                "已经生成「\(candidate.plan.name)」：\(candidate.summary)，"
                    + "使用 \(candidate.provider) / \(candidate.model)。"
                    + (candidate.gateFailures.isEmpty
                        ? "结构检查通过，预览后可以应用。"
                        : "但结构检查未通过："
                            + candidate.gateFailures.joined(separator: "；"))
            )
        } else if let error = assistantError {
            appendAssistantMessage(.assistant, "这次没有生成成功：\(error)")
        } else {
            appendAssistantMessage(.assistant, "没有产生候选，换个说法再试一次。")
        }
    }

    public func applyAssistantCandidate() {
        guard let candidate = assistantCandidate else { return }
        if installGenerated(
            sequence: candidate.sequence,
            assets: candidate.assets,
            durations: candidate.durations,
            label: candidate.plan.name
        ) {
            assistantCandidate = nil
            assistantError = nil
        }
    }

    @discardableResult
    func installGenerated(
        sequence: Sequence,
        assets: [AssetID: URL],
        durations: [AssetID: RationalTime],
        label: String
    ) -> Bool {
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            for (assetID, url) in assets {
                assetURLs[assetID] = url
                if assetKinds[assetID] == nil {
                    assetKinds[assetID] = .video
                }
            }
            for (assetID, duration) in durations {
                assetDurations[assetID] = duration
            }
            for clip in sequence.tracks.flatMap(\.clips) {
                switch clip.sourceKind {
                case .image:
                    assetKinds[clip.assetID] = .image
                case .video:
                    if assetKinds[clip.assetID] == nil {
                        assetKinds[clip.assetID] = .video
                    }
                case .text, .sequence:
                    break
                }
            }
            project = try project.addingSequence(sequence)
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            sequenceStack.removeAll()
            activate(sequence)
            succeed("已应用「\(label)」。")
            return true
        } catch {
            fail("应用 AI 剪辑失败：\(error)")
            return false
        }
    }

    private nonisolated static func makeCandidate(
        _ request: AssistantRequest,
        target: RationalTime,
        catalog: MediaCatalog,
        frameRate: RationalTime,
        stage: @escaping @Sendable (String) -> Void
    ) async throws -> AssistantCandidate {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try makeCandidateSync(
                        request,
                        target: target,
                        catalog: catalog,
                        frameRate: frameRate,
                        stage: stage
                    )
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private nonisolated static func makeCandidateSync(
        _ request: AssistantRequest,
        target: RationalTime,
        catalog: MediaCatalog,
        frameRate: RationalTime,
        stage: @escaping @Sendable (String) -> Void
    ) throws -> AssistantCandidate {
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            throw SemanticSidecarError.repoNotFound
        }
        let context = AssistantCutContext(
            request: request,
            target: target,
            catalog: catalog,
            frameRate: frameRate,
            repoRoot: repoRoot,
            stage: stage
        )
        let planned = try plannedCut(context)
        stage("编译与评分…")
        let compiled = try EditPlanCompiler.compile(
            plan: planned.plan,
            catalog: catalog,
            frameRate: frameRate
        )
        let score = StructuralEvaluator.evaluate(
            sequence: compiled.sequence,
            context: EditScoreContext(
                style: request.style,
                pacing: request.pacing,
                frameRate: frameRate,
                beats: nil
            )
        )
        let gates = EditScoreGates(
            minimumBeatAlignment: 0,
            minimumPacingFit: 0.55,
            requireTechnicalPass: true,
            requireBeatAlignment: false
        )
        return AssistantCandidate(
            plan: planned.plan,
            sequence: compiled.sequence,
            score: score,
            assets: compiled.assets,
            durations: compiled.durations,
            provider: planned.provider,
            model: planned.model,
            storyboardFrames: planned.storyboardFrames,
            gateFailures: gates.failures(for: score)
        )
    }

    private struct Planned {
        let plan: EditPlan
        let provider: String
        let model: String
        let storyboardFrames: Int
    }

    private nonisolated static func plannedCut(
        _ context: AssistantCutContext
    ) throws -> Planned {
        if context.request.provider.kind == .local {
            return try localCut(context)
        }
        return try cloudCut(context)
    }

    private nonisolated static func localCut(
        _ context: AssistantCutContext
    ) throws -> Planned {
        let request = context.request
        let catalog = context.catalog
        let stage = context.stage
        stage("加载本地语义模型…")
        let sidecar = SemanticSidecar(repoRoot: context.repoRoot)
        try sidecar.start()
        defer { sidecar.stop() }
        let client = try sidecar.client()
        for (index, asset) in catalog.assets.enumerated() {
            stage("分析素材 \(index + 1)/\(catalog.assets.count)…")
            _ = try client.analyze(
                assetID: asset.id,
                path: asset.url,
                transcribe: false,
                embed: true
            )
        }
        stage("按主题检索镜头…")
        let plan = try ThemeMontagePlanner().plan(
            request: ThemeMontageRequest(
                title: "主题混剪 · \(request.theme)",
                theme: request.theme,
                targetDuration: context.target,
                style: request.style,
                pacing: request.pacing
            ),
            catalog: catalog,
            search: { query in
                try client.search(query: query, topK: 16)
            }
        )
        return Planned(
            plan: plan,
            provider: "local",
            model: "chinese-clip-theme",
            storyboardFrames: 0
        )
    }

    // swiftlint:disable:next function_body_length
    private nonisolated static func cloudCut(
        _ context: AssistantCutContext
    ) throws -> Planned {
        let request = context.request
        let catalog = context.catalog
        let stage = context.stage
        guard request.allowCloud else {
            throw AssistantError.cloudDisabled
        }
        let trimmedKey = request.apiKey?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedKey.isEmpty || !request.provider.kind.needsKey else {
            throw AssistantError.missingKey
        }
        let apiKey = trimmedKey
        let brief = try CreativeBrief(
            title: "云规划 · \(request.theme)",
            style: request.style,
            pacing: request.pacing,
            targetDuration: context.target,
            platform: .horizontal16x9
        )
        let media = catalog.assets.map {
            LLMMediaInput(
                assetID: $0.id.description,
                path: $0.url.path,
                durationSeconds: EditTime.seconds($0.duration),
                label: $0.displayName
            )
        }
        stage("连接 \(request.provider.kind.displayName)…")
        let sidecar = AgentSidecar(repoRoot: context.repoRoot)
        try sidecar.start()
        defer { sidecar.stop() }
        let client = try sidecar.client()
        let result = try client.plan(
            brief: brief,
            media: media,
            provider: request.provider,
            apiKey: apiKey,
            maxStoryboardFrames: request.provider.includeImages ? 6 : 0
        )
        let plan = try LLMPlanCompiler.compile(
            result,
            targetDuration: context.target,
            catalog: catalog,
            frameRate: context.frameRate
        )
        return Planned(
            plan: plan,
            provider: result.provider,
            model: result.model,
            storyboardFrames: result.storyboardFrames
        )
    }
}
