// swiftlint:disable file_length
import AutoEdit
import EditTools
import Foundation
import TimelineCore

/// Forwards Swarm's runtime requests to the MainActor-owned UI state.
struct AgentUIResponder: SwarmAgentResponder {
    let answerQuestion: @Sendable (SwarmAgentQuestion) async -> String?
    let approveRequest: @Sendable (SwarmAgentApprovalRequest) async -> Bool

    func answer(to question: SwarmAgentQuestion) async -> String? {
        await answerQuestion(question)
    }

    func approve(_ request: SwarmAgentApprovalRequest) async -> Bool {
        await approveRequest(request)
    }
}

extension TimelineDemoModel {
    public var isAgentRunning: Bool {
        agentRunTask != nil
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    public func runAgent(
        instruction: String,
        provider: LLMProviderSettings,
        apiKey: String,
        allowNetwork: Bool
    ) {
        guard agentRunTask == nil else { return }
        let prompt = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        guard let sequence = currentSequence else {
            agentError = "当前没有可编辑的序列。先导入素材或打开一个工程。"
            return
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard provider.kind != .local else {
            agentError = "AI 剪辑只支持 DeepSeek。请先连接 DeepSeek。"
            return
        }
        guard !key.isEmpty else {
            agentError = "请先连接 DeepSeek 并填入 API key。"
            return
        }
        agentError = nil
        agentOutcome = nil
        agentStreamingText = ""
        agentToolEvents = []
        agentQuestion = nil
        agentApproval = nil
        agentStage = "读取素材与时间线…"
        assistantMessages.append(AssistantChatMessage(role: .user, text: prompt))
        let runID = UUID()
        agentRunID = runID
        if agentRuntime == nil {
            agentRuntime = agentRuntimeFactory?() ?? SwarmEditAgent()
        }
        guard let runtime = agentRuntime else {
            agentStage = nil
            agentError = "无法创建 AI 运行环境。"
            return
        }
        let projectSnapshot = project
        let sequenceID = sequence.id
        let frameRate = sequence.frameRate ?? project.frameRate
        let sandboxDirectory = projectURL?.deletingLastPathComponent()
        let repoRoot = SemanticSidecar.locateRepoRoot()
        let responder = makeAgentResponder()
        agentRunTask = Task { [weak self] in
            guard let self else { return }
            let assets = await self.makeAgentAssets()
            if Task.isCancelled {
                self.finishAgentRun(runID: runID, prompt: prompt, outcome: nil, error: nil)
                return
            }
            do {
                let work = Task.detached(priority: .userInitiated) {
                    () -> SwarmAgentOutcome in
                    var sidecar: AgentSidecar?
                    defer { sidecar?.stop() }
                    var webSearch: AgentWebSearchHandler?
                    if allowNetwork {
                        webSearch = Self.makeWebSearchHandler(
                            repoRoot: repoRoot,
                            apiKey: key,
                            retained: &sidecar
                        )
                    }
                    let hostTools: AgentHostToolContext? = allowNetwork
                        ? AgentHostToolContext(
                            sandboxDirectory: sandboxDirectory,
                            allowNetwork: true,
                            webSearch: webSearch
                        )
                        : nil
                    let request = SwarmAgentRequest(
                        project: projectSnapshot,
                        sequenceID: sequenceID,
                        assets: assets,
                        provider: provider,
                        apiKey: key,
                        frameRate: frameRate,
                        style: .vlog,
                        pacing: .moderate,
                        maxSteps: 12,
                        temperature: 0.3,
                        maxOutputTokens: 1500,
                        maxRepairRounds: 2,
                        maxReviewRounds: 1,
                        contextCharacterBudget: 48_000,
                        hostTools: hostTools,
                        onEvent: { [weak self] event in
                            Task { @MainActor [weak self] in
                                self?.handleAgentEvent(event, runID: runID)
                            }
                        }
                    )
                    return try await runtime.run(
                        instruction: prompt,
                        request: request,
                        responder: responder
                    )
                }
                self.agentWorkTask = work
                let outcome = try await work.value
                self.finishAgentRun(
                    runID: runID,
                    prompt: prompt,
                    outcome: outcome,
                    error: nil
                )
            } catch is CancellationError {
                self.finishAgentRun(
                    runID: runID,
                    prompt: prompt,
                    outcome: nil,
                    error: nil
                )
            } catch let error as SwarmAgentError {
                self.finishAgentRun(
                    runID: runID,
                    prompt: prompt,
                    outcome: nil,
                    error: error.message
                )
            } catch {
                self.finishAgentRun(
                    runID: runID,
                    prompt: prompt,
                    outcome: nil,
                    error: "AI 运行失败：\(error.localizedDescription)"
                )
            }
        }
    }

    private func makeAgentResponder() -> AgentUIResponder {
        AgentUIResponder(
            answerQuestion: { [weak self] question in
                await self?.presentAgentQuestion(question) ?? nil
            },
            approveRequest: { [weak self] request in
                await self?.presentAgentApproval(request) ?? false
            }
        )
    }

    private nonisolated static func makeWebSearchHandler(
        repoRoot: URL?,
        apiKey: String,
        retained sidecar: inout AgentSidecar?
    ) -> AgentWebSearchHandler? {
        guard let repoRoot else { return nil }
        let service = AgentSidecar(repoRoot: repoRoot)
        do {
            try service.start()
            sidecar = service
        } catch {
            return nil
        }
        guard let client = try? service.client() else {
            sidecar?.stop()
            sidecar = nil
            return nil
        }
        let bridge = AgentWebSearchBridge(client: client, apiKey: apiKey)
        return { query in try bridge.search(query) }
    }

    // MARK: - Questions and approvals

    private func presentAgentQuestion(_ question: SwarmAgentQuestion) async -> String? {
        if Task.isCancelled { return nil }
        let id = UUID(uuidString: question.id) ?? UUID()
        if agentQuestion?.id != id {
            agentQuestion = AgentQuestion(
                id: id,
                prompt: question.prompt,
                options: question.options,
                allowsFreeText: question.allowsFreeText,
                allowsSkip: true
            )
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
                if Task.isCancelled || agentAnswerContinuation != nil {
                    continuation.resume(returning: nil)
                } else {
                    agentAnswerContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resumeAgentAnswer(nil)
            }
        }
    }

    private func presentAgentApproval(
        _ request: SwarmAgentApprovalRequest
    ) async -> Bool {
        if Task.isCancelled { return false }
        let id = UUID(uuidString: request.id) ?? UUID()
        if agentApproval?.id != id {
            agentApproval = AgentApproval(
                id: id,
                toolName: request.toolName,
                summary: request.summary,
                detail: request.detail
            )
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled || agentApprovalContinuation != nil {
                    continuation.resume(returning: false)
                } else {
                    agentApprovalContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.resumeAgentApproval(false)
            }
        }
    }

    private func resumeAgentAnswer(_ answer: String?) {
        guard let continuation = agentAnswerContinuation else { return }
        agentAnswerContinuation = nil
        continuation.resume(returning: answer)
    }

    private func resumeAgentApproval(_ allowed: Bool) {
        guard let continuation = agentApprovalContinuation else { return }
        agentApprovalContinuation = nil
        continuation.resume(returning: allowed)
    }

    public func answerAgentQuestion(_ answer: String?) {
        guard agentQuestion != nil else { return }
        agentQuestion = nil
        resumeAgentAnswer(answer)
    }

    public func answerAgentApproval(_ allowed: Bool) {
        guard agentApproval != nil else { return }
        agentApproval = nil
        resumeAgentApproval(allowed)
    }

    // MARK: - Events

    private func handleAgentEvent(_ event: SwarmAgentEvent, runID: UUID) {
        guard agentRunID == runID else { return }
        switch event {
        case let .textDelta(delta):
            agentStreamingText += delta
            agentStage = nil
        case let .toolStarted(name, preview):
            if name == "ask_user" { return }
            agentToolEvents.append(
                AgentToolEvent(name: name, preview: preview, state: .running)
            )
        case let .toolFinished(name, succeeded, message):
            if name == "ask_user" { return }
            if let index = agentToolEvents.lastIndex(where: {
                $0.name == name && $0.state == .running
            }) {
                agentToolEvents[index].state = succeeded ? .succeeded : .failed
                agentToolEvents[index].message = message
            }
        case let .reviewFindings(findings):
            agentStage = findings.isEmpty
                ? nil
                : "结构检查发现 \(findings.count) 条问题，正在让 AI 修正…"
        case .question, .approval:
            // The responder path owns the cards; events would duplicate them.
            break
        }
    }

    // MARK: - Run lifecycle

    private func finishAgentRun(
        runID: UUID,
        prompt: String,
        outcome: SwarmAgentOutcome?,
        error: String?
    ) {
        guard agentRunID == runID else { return }
        agentRunID = nil
        agentRunTask = nil
        agentWorkTask = nil
        agentQuestion = nil
        agentApproval = nil
        resumeAgentAnswer(nil)
        resumeAgentApproval(false)
        agentStage = nil
        agentStreamingText = ""
        if let error {
            agentError = error
            assistantMessages.append(
                AssistantChatMessage(
                    role: .assistant,
                    text: "这次没有完成：\(error)"
                )
            )
            return
        }
        guard let outcome else { return }
        let summary = outcome.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        agentOutcome = AgentOutcome(
            project: outcome.project,
            sequenceID: outcome.sequenceID,
            summary: summary,
            findings: outcome.findings.map(\.message),
            gatePassed: outcome.gatePassed,
            steps: outcome.steps.count,
            toolCallCount: outcome.toolCalls.count,
            prompt: prompt
        )
        assistantMessages.append(
            AssistantChatMessage(
                role: .assistant,
                text: summary.isEmpty ? "结果已生成，确认后应用到时间线。" : summary
            )
        )
    }

    public func cancelAgentRun() {
        guard let task = agentRunTask else { return }
        agentRunTask = nil
        agentRunID = nil
        agentWorkTask?.cancel()
        agentWorkTask = nil
        agentQuestion = nil
        agentApproval = nil
        resumeAgentAnswer(nil)
        resumeAgentApproval(false)
        task.cancel()
        agentStage = nil
        agentStreamingText = ""
        assistantMessages.append(
            AssistantChatMessage(role: .assistant, text: "已停止。时间线没有被改动。")
        )
        if let runtime = agentRuntime {
            Task.detached { await runtime.resetConversation() }
        }
    }

    // MARK: - Apply / history

    public func applyAgentOutcome(view: Bool) {
        guard let outcome = agentOutcome else { return }
        applyAgentProject(
            outcome.project,
            sequenceID: outcome.sequenceID,
            prompt: outcome.prompt,
            summary: outcome.summary,
            gatePassed: outcome.gatePassed,
            findingCount: outcome.findings.count,
            recordHistory: true,
            view: view
        )
    }

    public func discardAgentOutcome() {
        agentOutcome = nil
    }

    public func applyAgentRunRecord(_ record: AgentRunRecord) {
        applyAgentProject(
            record.project,
            sequenceID: record.sequenceID,
            prompt: record.prompt,
            summary: record.summary,
            gatePassed: record.gatePassed,
            findingCount: record.findingCount,
            recordHistory: false,
            view: true
        )
    }

    public func deleteAgentRunRecord(_ id: UUID) {
        agentRunHistory.removeAll { $0.id == id }
        agentRunHistoryStore.save(agentRunHistory)
    }

    public func clearAgentRunHistory() {
        agentRunHistory = []
        agentRunHistoryStore.save([])
    }

    // swiftlint:disable:next function_parameter_count
    private func applyAgentProject(
        _ edited: Project,
        sequenceID: SequenceID,
        prompt: String,
        summary: String,
        gatePassed: Bool,
        findingCount: Int,
        recordHistory: Bool,
        view: Bool
    ) {
        guard let editedSequence = edited.sequences.first(where: { $0.id == sequenceID })
            ?? edited.sequences.first
        else {
            agentError = "结果里没有可用的序列。"
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        project = edited
        undoStack.append(snapshot)
        redoStack.removeAll()
        syncHistoryAvailability()
        let target = project.sequences.first { $0.id == editedSequence.id } ?? editedSequence
        activate(target)
        agentOutcome = nil
        agentError = nil
        if recordHistory {
            let record = AgentRunRecord(
                prompt: prompt.isEmpty ? "AI 剪辑" : prompt,
                title: target.name.isEmpty ? "AI 剪辑" : target.name,
                summary: summary,
                sequenceID: target.id,
                timelineVersion: 1,
                gatePassed: gatePassed,
                findingCount: findingCount,
                project: edited
            )
            agentRunHistory.insert(record, at: 0)
            if agentRunHistory.count > 20 {
                agentRunHistory = Array(agentRunHistory.prefix(20))
            }
            agentRunHistoryStore.save(agentRunHistory)
        }
        succeed("已应用 AI 剪辑「\(target.name)」。可用撤销恢复。")
        if view {
            page = .edit
            if !isPlaying {
                togglePlayback()
            }
        }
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
}
