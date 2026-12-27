// swiftlint:disable file_length
import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

enum ThemeAssistantError: LocalizedError, Equatable {
    case missingVisuals
    case musicTooShort
    case localProvider
    case cloudDisabled
    case missingKey
    case invalidDuration

    var errorDescription: String? {
        switch self {
        case .missingVisuals:
            "主题成片只使用已导入的素材。请先导入视频或照片。"
        case .musicTooShort:
            "所选配乐短于成片时长。请换一首更长的配乐，或把成片时长改短。"
        case .localProvider:
            "主题成片需要连接 DeepSeek。请在设置里验证并连接。"
        case .cloudDisabled:
            "还没有连接 DeepSeek：请先在 AI 模型设置里验证 API key。"
        case .missingKey:
            "请先连接 DeepSeek 并填入 API key。"
        case .invalidDuration:
            "无法根据当前素材得到有效的成片时长。"
        }
    }
}

struct ThemeMusicAsset: Identifiable, Sendable {
    let id: AssetID
    let url: URL
    let duration: RationalTime
    let name: String
}

extension TimelineDemoModel {
    static let maximumAutomaticThemeSeconds = 120.0

    /// Visuals used by the theme cut. Music is kept separately and is optional;
    /// when selected it is never treated as a picture source.
    var themeVisualAssets: [MediaAsset] {
        assistantTemplateAssets.filter {
            $0.kind != .audio && !Self.isAudioFile($0.url)
        }
    }

    var themeMusicAssets: [ThemeMusicAsset] {
        musicAssets.compactMap { assetID, url in
            guard let duration = musicDurations[assetID], duration > .zero else {
                return nil
            }
            return ThemeMusicAsset(
                id: assetID,
                url: url,
                duration: duration,
                name: url.lastPathComponent
            )
        }
        .sorted { $0.name < $1.name }
    }

    /// The generation Task belongs to the model, not to AssistantPage. Leaving
    /// the AI page must not cancel a running theme cut; only starting another
    /// generation cancels the previous one.
    public func startThemeGeneration(_ request: ThemeAssistantRequest) {
        themeGenerationTask?.cancel()
        themeGenerationTask = Task { [weak self] in
            guard let self else { return }
            await self.generateThemeAssistant(request)
            guard !Task.isCancelled else { return }
            self.appendThemeGenerationReply()
        }
    }

    // swiftlint:disable:next function_body_length
    public func generateThemeAssistant(
        _ request: ThemeAssistantRequest
    ) async {
        assistantError = nil
        assistantStage = "准备本地素材…"
        themeCandidate = nil
        templateCandidate = nil
        assistantCandidate = nil
        let visuals = themeVisualAssets
        guard !visuals.isEmpty else {
            assistantStage = nil
            assistantError = ThemeAssistantError.missingVisuals.errorDescription
            return
        }
        let music = request.musicAssetID.flatMap { musicID in
            themeMusicAssets.first(where: { $0.id == musicID })
        }
        if request.musicAssetID != nil, music == nil {
            assistantStage = nil
            assistantError = "所选配乐已不在媒体池中；请重新选择，或改为「无配乐」。"
            return
        }
        guard let target = Self.themeTarget(
            requested: request.targetSeconds,
            visuals: visuals
        ) else {
            assistantStage = nil
            assistantError = ThemeAssistantError.invalidDuration.errorDescription
            return
        }
        if let music, music.duration < target {
            assistantStage = nil
            assistantError = ThemeAssistantError.musicTooShort.errorDescription
            return
        }
        let musicAsset = music.map { item in
            MediaAsset(
                id: item.id,
                url: item.url,
                duration: item.duration,
                displayName: item.name,
                kind: .audio
            )
        }
        do {
            let candidate = try await Self.buildThemeCandidate(
                request,
                visuals: visuals,
                music: musicAsset,
                target: target,
                frameRate: project.frameRate,
                stage: { [weak self] text in
                    Task { @MainActor in self?.assistantStage = text }
                }
            )
            guard !Task.isCancelled else { return }
            themeCandidate = candidate
            assistantStage = nil
            let entry = ThemeHistoryEntry(prompt: request.prompt, candidate: candidate)
            themeHistory.insert(entry, at: 0)
            if themeHistory.count > 12 {
                themeHistory = Array(themeHistory.prefix(12))
            }
            ThemeHistoryStore().save(themeHistory)
            if candidate.gateFailures.isEmpty {
                succeed("主题成片已生成：\(candidate.summary)。")
            } else {
                assistantError = candidate.gateFailures.joined(separator: "；")
            }
        } catch let error as AgentClientError {
            assistantStage = nil
            assistantError = Self.themeAgentErrorMessage(error)
        } catch {
            assistantStage = nil
            assistantError = error.localizedDescription
        }
    }

    public func appendThemeGenerationReply() {
        if let candidate = themeCandidate {
            appendAssistantMessage(
                .assistant,
                "主题成片「\(candidate.title)」：\(candidate.summary)。"
                    + "只使用了已导入的素材与所选配乐（可留空），没有下载任何新素材；"
                    + "确认后应用为新序列，再在交付页导出。"
            )
        } else if let error = assistantError {
            appendAssistantMessage(.assistant, "这次没有生成主题成片：\(error)")
        } else {
            appendAssistantMessage(.assistant, "没有产生主题成片，换个说法再试一次。")
        }
    }

    public func applyThemeCandidate() {
        guard let candidate = themeCandidate else { return }
        if installGenerated(
            sequence: candidate.sequence,
            assets: candidate.assets,
            durations: candidate.durations,
            label: candidate.title
        ) {
            themeCandidate = nil
        }
    }

    public func discardThemeCandidate() {
        themeCandidate = nil
        assistantError = nil
    }

    public func restoreThemeHistory(_ entry: ThemeHistoryEntry) {
        themeCandidate = entry.candidate
        assistantError = nil
        appendAssistantMessage(
            .assistant,
            "已载入历史候选「\(entry.candidate.title)」：\(entry.candidate.summary)。"
        )
    }

    public func applyThemeCandidateAndView() {
        guard themeCandidate != nil else { return }
        applyThemeCandidate()
        guard themeCandidate == nil else { return }
        page = .edit
        if !isPlaying {
            togglePlayback()
        }
    }

    public func applyThemeHistoryEntryAndView(_ entry: ThemeHistoryEntry) {
        themeCandidate = entry.candidate
        applyThemeCandidateAndView()
    }

    public func clearThemeHistory() {
        themeHistory = []
        ThemeHistoryStore().save([])
    }

    static func themeTarget(
        requested: Double?,
        visuals: [MediaAsset]
    ) -> RationalTime? {
        let seconds: Double
        if let requested, requested > 0 {
            seconds = requested
        } else {
            let sum = visuals.reduce(0.0) {
                $0 + max(EditTime.seconds($1.duration), 0.05)
            }
            // A whole-second target is much easier for the cloud planner's
            // exact duration-sum validator to hit than a sum like 49.88s.
            seconds = min(max(sum.rounded(), 1), maximumAutomaticThemeSeconds)
        }
        guard seconds.isFinite, seconds > 0 else { return nil }
        return EditTime.time(seconds: seconds, denominator: 1000)
    }

    nonisolated static func themeAgentErrorMessage(
        _ error: AgentClientError
    ) -> String {
        switch error {
        case let .server(code, message):
            if code == "network_error" {
                return "无法连接 DeepSeek：网络不可用或请求超时。"
            }
            if code == "invalid_plan" {
                return "DeepSeek 返回的镜头计划未通过校验：\(message)"
            }
            return "DeepSeek 调用失败：\(message)"
        case .unavailable, .transport:
            return "无法启动或连接 agent sidecar。请确认已按 README 安装 Python 依赖。"
        case .decoding:
            return "DeepSeek 返回了无法识别的响应。"
        }
    }

    nonisolated static func themeFallbackTitle(_ prompt: String) -> String {
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init)
            ?? prompt
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "主题成片" : String(trimmed.prefix(16))
    }

    // swiftlint:disable:next function_parameter_count function_body_length
    private nonisolated static func buildThemeCandidate(
        _ request: ThemeAssistantRequest,
        visuals: [MediaAsset],
        music: MediaAsset?,
        target: RationalTime,
        frameRate: RationalTime,
        stage: @escaping @Sendable (String) -> Void
    ) async throws -> ThemeAssistantCandidate {
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            throw SemanticSidecarError.repoNotFound
        }
        guard request.provider.kind != .local else {
            throw ThemeAssistantError.localProvider
        }
        guard request.allowCloud else {
            throw ThemeAssistantError.cloudDisabled
        }
        let key = request.apiKey?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty || !request.provider.kind.needsKey else {
            throw ThemeAssistantError.missingKey
        }
        let visualCatalog = try MediaCatalog(assets: visuals)
        let catalog = try MediaCatalog(
            assets: visuals + (music.map { [$0] } ?? [])
        )
        return try await Task.detached(priority: .userInitiated) {
            stage("连接 \(request.provider.kind.displayName)…")
            let sidecar = AgentSidecar(repoRoot: repoRoot)
            try sidecar.start()
            defer { sidecar.stop() }
            let client = try sidecar.client()
            let media = visuals.map {
                LLMMediaInput(
                    assetID: $0.id.description,
                    path: $0.url.path,
                    durationSeconds: EditTime.seconds($0.duration),
                    label: $0.displayName
                )
            }
            let reference = request.reference.trimmingCharacters(in: .whitespacesAndNewlines)
            let briefTitle = reference.isEmpty
                ? request.prompt
                : "\(request.prompt)\n参考风格（只参考节奏、镜头与质感，不复制内容）：\(reference)"
            let brief = try CreativeBrief(
                title: briefTitle,
                style: request.style,
                pacing: request.pacing,
                targetDuration: target,
                platform: .horizontal16x9
            )
            stage("理解主题并选择本地镜头…")
            let editPlan: EditPlan
            do {
                let planned = try client.plan(
                    brief: brief,
                    media: media,
                    provider: request.provider,
                    apiKey: key,
                    maxStoryboardFrames: request.provider.includeImages ? 6 : 0
                )
                editPlan = try LLMPlanCompiler.compile(
                    planned,
                    targetDuration: target,
                    catalog: visualCatalog,
                    frameRate: frameRate
                )
            } catch let error as AgentClientError {
                guard case let .server(code, _) = error, code == "invalid_plan" else {
                    throw error
                }
                // The cloud planner is strict about exact duration sums. A
                // theme cut can still be built from the local material, so
                // keep going with a deterministic fallback instead of failing.
                stage("云镜头计划未通过校验，改用本地顺序兜底…")
                editPlan = try ThemeFallbackPlanner.plan(
                    name: Self.themeFallbackTitle(request.prompt),
                    targetDuration: target,
                    visuals: visuals,
                    style: request.style,
                    pacing: request.pacing
                )
            }
            let shotList = editPlan.shots.enumerated().map { index, shot in
                ThemeCaptionShot(
                    index: index,
                    duration: shot.duration,
                    label: visualCatalog.asset(shot.assetID)?.displayName
                )
            }
            stage("写主题字幕…")
            let captions = try ThemeCaptionPlanner().plan(
                request: ThemeCaptionRequest(
                    prompt: request.prompt,
                    title: editPlan.name,
                    reference: reference,
                    style: request.style,
                    pacing: request.pacing,
                    mode: request.captions,
                    shots: shotList
                ),
                client: client,
                provider: request.provider,
                apiKey: key
            )
            stage("排布镜头、字幕与音频…")
            let reel = try ThemeReelComposer.compose(
                ThemeReelRequest(
                    title: editPlan.name,
                    style: request.style,
                    pacing: request.pacing,
                    editPlan: editPlan,
                    captions: captions.captions,
                    musicAssetID: music?.id
                ),
                catalog: catalog,
                frameRate: frameRate
            )
            stage("编译与评分…")
            let compiled = try TemplateCompiler.compile(
                plan: reel.plan,
                catalog: catalog,
                frameRate: frameRate
            )
            let polished = try ThemeReelLook.applying(
                request.style,
                to: compiled.sequence
            )
            return ThemeAssistantCandidate(
                plan: reel.plan,
                sequence: polished,
                score: reel.score,
                assets: compiled.assets,
                durations: compiled.durations,
                gateFailures: reel.gateFailures,
                captionsEnabled: reel.captionsEnabled,
                captionCount: reel.captionCount,
                musicName: music?.displayName ?? ""
            )
        }.value
    }
}
