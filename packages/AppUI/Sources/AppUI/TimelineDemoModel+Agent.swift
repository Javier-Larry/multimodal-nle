import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    private struct AgentRunSetup: Sendable {
        let instruction: String
        let project: Project
        let sequenceID: SequenceID
        let frameRate: RationalTime
        let assets: [AgentAsset]
        let provider: LLMProviderSettings
        let key: String
        let allowCloud: Bool
        let sandboxDirectory: URL?
        let webSearchAPIKey: String
        let allowNetworkTools: Bool
        let count: Int
        let mode: EditAgentMode
        let onlyCutClipID: ClipID?
        let repoRoot: URL
        let onDelta: @Sendable (Int, String) -> Void
    }

    /// Runs the tool-loop agent against the current sequence. The project is
    /// never mutated here: candidates keep their own edited copy until the
    /// user applies one.
    public func runAgentInstruction(
        _ instruction: String,
        candidateCount: Int,
        provider: LLMProviderSettings,
        apiKey: String?,
        allowCloud: Bool = true,
        webSearchAPIKey: String? = nil,
        allowNetworkTools: Bool = false,
        mode: EditAgentMode = .cut,
        onlyCutClipID: ClipID? = nil
    ) async {
        resetAgentRun()
        guard let setup = await makeAgentSetup(
            instruction,
            candidateCount: candidateCount,
            provider: provider,
            apiKey: apiKey,
            allowCloud: allowCloud,
            webSearchAPIKey: webSearchAPIKey,
            allowNetworkTools: allowNetworkTools,
            mode: mode,
            onlyCutClipID: onlyCutClipID
        ) else { return }
        agentStage = "连接 \(provider.kind.displayName)…"
        do {
            let outcomes = try await Self.performAgentRun(setup)
            agentStreamingText = ""
            agentStage = nil
            if mode == .plan {
                agentCandidates = []
                if let outcome = outcomes.first {
                    agentPlan = AgentEditPlan(
                        instruction: instruction,
                        outcome: outcome
                    )
                    appendAssistantMessage(
                        .assistant,
                        "计划已生成；没有改动时间线。确认后点「按计划开剪」。\n\n"
                            + outcome.summary
                    )
                }
            } else {
                agentCandidates = outcomes.map { AgentEditCandidate(outcome: $0) }
                if let first = agentCandidates.first {
                    appendAssistantMessage(
                        .assistant,
                        "给出 \(agentCandidates.count) 个候选，最高分：\(first.summary)。"
                            + "确认后应用；应用可以一次撤销。"
                    )
                }
            }
        } catch {
            agentStage = nil
            agentStreamingText = ""
            agentError = String(describing: error)
            appendAssistantMessage(.assistant, "这次没有改成：\(error)")
        }
    }

    private func resetAgentRun() {
        agentError = nil
        agentReview = nil
        agentReviewCandidateID = nil
        agentCandidates = []
        agentPlan = nil
        agentStreamingText = ""
    }

    // swiftlint:disable:next function_parameter_count function_body_length
    private func makeAgentSetup(
        _ instruction: String,
        candidateCount: Int,
        provider: LLMProviderSettings,
        apiKey: String?,
        allowCloud: Bool,
        webSearchAPIKey: String?,
        allowNetworkTools: Bool,
        mode: EditAgentMode,
        onlyCutClipID: ClipID?
    ) async -> AgentRunSetup? {
        guard let sequence = currentSequence else {
            agentError = "当前没有可编辑的序列。"
            return nil
        }
        if mode == .onlyCut {
            let targetExists = onlyCutClipID.map { targetID in
                sequence.tracks.contains { track in
                    track.clips.contains { $0.id == targetID }
                }
            } ?? false
            guard targetExists else {
                agentError = "Only Cut 需要先在当前序列选择一个片段。"
                return nil
            }
        }
        guard provider.kind != .local else {
            agentError = "剪辑指令只支持 DeepSeek。请在 AI 模型设置里连接 DeepSeek。"
            return nil
        }
        guard allowCloud else {
            agentError = "还没有连接 DeepSeek：请先在 AI 模型设置里验证 API key。"
            return nil
        }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty || !provider.kind.needsKey else {
            agentError = "请先连接 DeepSeek 并填入 API key。"
            return nil
        }
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            agentError = "找不到仓库内的 agent sidecar。"
            return nil
        }
        let project = self.project
        let onDelta: @Sendable (Int, String) -> Void = { [weak self] index, text in
            Task { @MainActor in
                guard let self else { return }
                if self.agentStreamingCandidate != index {
                    self.agentStreamingCandidate = index
                    self.agentStreamingText = ""
                }
                self.agentStreamingText += text
            }
        }
        return AgentRunSetup(
            instruction: instruction,
            project: project,
            sequenceID: sequence.id,
            frameRate: sequence.frameRate ?? project.frameRate,
            assets: await makeAgentAssets(),
            provider: provider,
            key: key,
            allowCloud: allowCloud,
            sandboxDirectory: projectURL?.deletingLastPathComponent(),
            webSearchAPIKey: webSearchAPIKey?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            allowNetworkTools: allowNetworkTools,
            count: mode == .plan ? 1 : max(1, min(3, candidateCount)),
            mode: mode,
            onlyCutClipID: mode == .onlyCut ? onlyCutClipID : nil,
            repoRoot: repoRoot,
            onDelta: onDelta
        )
    }

    // swiftlint:disable:next function_body_length
    private nonisolated static func performAgentRun(
        _ setup: AgentRunSetup
    ) async throws -> [EditAgentOutcome] {
        try await Task.detached(priority: .userInitiated) {
            let sidecar = AgentSidecar(repoRoot: setup.repoRoot)
            try sidecar.start()
            defer { sidecar.stop() }
            let client = try sidecar.client()
            let conversation = CloudAgentConversation(
                client: client,
                provider: setup.provider,
                apiKey: setup.key,
                temperature: 0.3,
                maxOutputTokens: 1500
            )
            let agent = EditAgent(conversation: conversation)
            let bridge = setup.webSearchAPIKey.isEmpty
                ? nil
                : AgentWebSearchBridge(
                    client: client,
                    apiKey: setup.webSearchAPIKey
                )
            var webSearch: AgentWebSearchHandler?
            if let bridge {
                webSearch = { query in
                    try bridge.search(query)
                }
            }
            let hostTools = AgentHostToolContext(
                sandboxDirectory: setup.allowNetworkTools
                    ? setup.sandboxDirectory
                    : nil,
                allowNetwork: setup.allowNetworkTools,
                webSearch: webSearch
            )
            var results: [EditAgentOutcome] = []
            for index in 0..<setup.count {
                let request = EditAgentRequest(
                    instruction: setup.instruction,
                    project: setup.project,
                    sequenceID: setup.sequenceID,
                    assets: setup.assets,
                    provider: setup.provider,
                    apiKey: setup.key,
                    frameRate: setup.frameRate,
                    style: .vlog,
                    pacing: .moderate,
                    maxSteps: 8,
                    maxRepairRounds: 2,
                    maxReviewRounds: 1,
                    temperature: 0.3,
                    maxOutputTokens: 1500,
                    mode: setup.mode,
                    targetClipID: setup.onlyCutClipID,
                    hostTools: hostTools,
                    onDelta: { text in setup.onDelta(index, text) }
                )
                results.append(try agent.run(request))
            }
            return results.sorted { $0.rank > $1.rank }
        }.value
    }

    /// Deterministic review always runs; vision review needs a provider that
    /// accepts image paths over the sidecar.
    public func reviewAgentCandidate( // swiftlint:disable:this function_body_length
        _ candidate: AgentEditCandidate,
        provider: LLMProviderSettings,
        apiKey: String?,
        allowCloud: Bool = true
    ) async {
        guard let sequence = candidate.sequence else { return }
        guard allowCloud else {
            agentError = "还没有连接 DeepSeek：请先在 AI 模型设置里验证 API key。"
            return
        }
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            agentError = "找不到仓库内的 agent sidecar。"
            return
        }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty || !provider.kind.needsKey else {
            agentError = "视觉复审需要 API key。"
            return
        }
        agentStage = "视觉复审…"
        agentReviewCandidateID = candidate.id
        let project = candidate.outcome.project
        let frameRate = sequence.frameRate ?? project.frameRate
        do {
            let sidecar = AgentSidecar(repoRoot: repoRoot)
            try sidecar.start()
            defer { sidecar.stop() }
            let service = CloudDraftCritiqueService(
                client: try sidecar.client(),
                provider: provider,
                apiKey: key
            )
            let report = try await DraftReviewPipeline.review(
                DraftReviewRequest(
                    project: project,
                    sequenceID: candidate.outcome.sequenceID,
                    assets: assetURLs,
                    settings: try RenderSettings(
                        width: 960,
                        height: 540,
                        frameRate: frameRate
                    ),
                    frameRate: frameRate,
                    aspectRatio: 16.0 / 9.0,
                    style: .vlog,
                    pacing: .moderate,
                    maximumFrames: 4,
                    directory: reviewDirectory(),
                    critiqueService: service
                )
            )
            agentReview = report
            agentStage = nil
        } catch {
            agentStage = nil
            agentError = String(describing: error)
        }
    }

    public func applyAgentCandidate(_ candidate: AgentEditCandidate) {
        guard let edited = candidate.sequence else {
            agentError = "候选序列已经不存在。"
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        do {
            let sequences = project.sequences.map {
                $0.id == edited.id ? edited : $0
            }
            project = try Project(
                schemaVersion: project.schemaVersion,
                frameRate: project.frameRate,
                sequences: sequences
            )
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            activate(edited)
            agentCandidates = []
            agentReview = nil
            agentReviewCandidateID = nil
            agentError = nil
            succeed(
                "已应用 AI 剪辑「\(candidate.outcome.summary.isEmpty ? "未命名" : candidate.outcome.summary)」。"
            )
        } catch {
            fail("应用 AI 剪辑失败：\(error)")
        }
    }

    public func discardAgentCandidates() {
        agentCandidates = []
        agentReview = nil
        agentReviewCandidateID = nil
        agentStreamingText = ""
        agentError = nil
    }

    public func discardAgentPlan() {
        agentPlan = nil
        agentStreamingText = ""
        agentError = nil
    }

    private func makeAgentAssets() async -> [AgentAsset] {
        var assets: [AgentAsset] = []
        for (assetID, url) in assetURLs.sorted(by: { $0.value.path < $1.value.path }) {
            let facts = try? await AssetPerceptionProbe.inspect(url: url)
            let duration = assetDurations[assetID]
                .map { Double($0.num) / Double($0.den) }
                ?? facts?.durationSeconds
                ?? 1
            assets.append(
                AgentAsset(
                    id: assetID,
                    url: url,
                    label: url.lastPathComponent,
                    durationSeconds: max(0.1, duration),
                    facts: facts
                )
            )
        }
        return assets
    }

    private func reviewDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-agent-review", isDirectory: true)
    }
}
