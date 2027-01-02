import AutoEdit
import EditTools
import Foundation
import MediaTools
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Handles one MCP bridge request. Pure timeline tools, media tools and
    /// host tools share one authority and one live project.
    func handleToolBridge(_ data: Data, apiKey: String = "") async -> Data {
        let request: NLEToolBridgeRequest
        do {
            request = try JSONDecoder().decode(NLEToolBridgeRequest.self, from: data)
        } catch {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: false, error: "Invalid bridge request: \(error)")
            )
        }
        switch request.operation {
        case "ping":
            return NLEToolBridge.responseData(NLEToolBridgeResponse(succeeded: true))
        case "list":
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(
                    succeeded: true,
                    tools: AppAgentToolBridge.descriptors(),
                    text: AppAgentToolBridge.serverInstructions
                )
            )
        case "call":
            return await callBridgeTool(request, data: data, apiKey: apiKey)
        default:
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(
                    succeeded: false,
                    error: "Unknown bridge op \(request.operation)"
                )
            )
        }
    }

    private func callBridgeTool(
        _ request: NLEToolBridgeRequest,
        data: Data,
        apiKey: String
    ) async -> Data {
        guard let tool = request.tool, !tool.isEmpty else {
            return NLEToolBridge.responseData(
                NLEToolBridgeResponse(succeeded: false, error: "Missing tool name")
            )
        }
        let arguments = request.arguments ?? .object([:])
        if AppAgentToolBridge.hostToolNames.contains(tool) {
            return await callHostTool(tool, arguments: arguments, apiKey: apiKey)
        }
        if AppAgentToolBridge.bottomLayerToolNames.contains(tool) {
            return await callBottomLayerTool(tool, arguments: arguments)
        }
        if AppAgentEditingCatalog.toolNames.contains(tool) {
            return await callAgentEditingTool(tool, arguments: arguments)
        }
        if MediaToolCatalog.all.contains(where: { $0.name == tool }) {
            return await callMediaTool(tool, arguments: arguments)
        }
        // Pure timeline tools keep their existing synchronous path.
        let handled = NLEToolBridge.handle(
            data,
            project: project,
            timelineVersion: bridgeTimelineVersion,
            sequenceID: sequenceID
        )
        if let outcome = handled.outcome {
            applyBridgeOutcome(
                project: outcome.project,
                timelineVersion: outcome.timelineVersion,
                assets: nil,
                result: outcome.result,
                mutated: outcome.mutated
            )
        }
        return NLEToolBridge.responseData(handled.response)
    }

    private func callMediaTool(_ tool: String, arguments: JSONValue) async -> Data {
        var expected = bridgeTimelineVersion
        if case let .object(fields) = arguments,
           case let .integer(raw)? = fields["expected_timeline_version"],
           let value = Int(exactly: raw) {
            expected = value
        }
        var engine = MediaToolEngine(
            project: project,
            timelineVersion: bridgeTimelineVersion,
            assets: assetURLs
        )
        let result = await engine.apply(
            MediaToolCall(
                tool: tool,
                arguments: arguments,
                expectedTimelineVersion: expected
            )
        )
        let mutated = result.isOK && engine.timelineVersion != bridgeTimelineVersion
        applyBridgeOutcome(
            project: engine.project,
            timelineVersion: engine.timelineVersion,
            assets: engine.assets,
            result: result,
            mutated: mutated
        )
        return NLEToolBridge.responseData(
            NLEToolBridgeResponse(
                succeeded: true,
                text: NLEToolBridge.encodeToolResult(result),
                isError: !result.isOK
            )
        )
    }

    private func callHostTool(
        _ tool: String,
        arguments: JSONValue,
        apiKey: String
    ) async -> Data {
        let sandbox = projectURL?.deletingLastPathComponent()
        let allowNetwork = agentAllowNetwork
        let searchHandler = allowNetwork ? Self.makeHostSearchHandler(apiKey: apiKey) : nil
        let context = AgentHostToolContext(
            sandboxDirectory: sandbox,
            allowNetwork: allowNetwork,
            webSearch: searchHandler
        )
        let runner = AgentHostToolRunner(context: context)
        let version = bridgeTimelineVersion
        let result = await Task.detached(priority: .userInitiated) {
            runner.execute(tool: tool, arguments: arguments, timelineVersion: version)
        }.value
        applyBridgeOutcome(
            project: project,
            timelineVersion: bridgeTimelineVersion,
            assets: nil,
            result: result,
            mutated: false
        )
        return NLEToolBridge.responseData(
            NLEToolBridgeResponse(
                succeeded: true,
                text: NLEToolBridge.encodeToolResult(result),
                isError: !result.isOK
            )
        )
    }

    /// Host tools run in a background task, but they still share the app's
    /// Keychain key and the same sandboxed sidecar used by every other call.
    nonisolated static func makeHostSearchHandler(apiKey: String) -> AgentWebSearchHandler? {
        guard !apiKey.isEmpty, let repoRoot = SemanticSidecar.locateRepoRoot() else {
            return nil
        }
        return { query in
            let sidecar = AgentSidecar(repoRoot: repoRoot)
            defer { sidecar.stop() }
            try sidecar.start()
            let client = try sidecar.client()
            return try client.webSearch(
                query: query,
                apiKey: apiKey,
                baseURL: LLMProviderKind.deepseek.defaultBaseURL
            )
        }
    }

    /// Applies one executed tool outcome to the live timeline. A mutating call
    /// is one ordinary undoable edit and is saved immediately, so leaving the
    /// AI page or restarting the app cannot lose it.
    private func applyBridgeOutcome(
        project newProject: Project,
        timelineVersion: Int,
        assets newAssets: [AssetID: URL]?,
        result: EditTools.ToolResult,
        mutated: Bool
    ) {
        guard mutated else {
            bridgeTimelineVersion = timelineVersion
            return
        }
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        undoStack.append(snapshot)
        redoStack.removeAll()
        project = newProject
        if let newAssets {
            assetURLs = newAssets
            refreshBridgeAssetDurations()
        }
        bridgeTimelineVersion = timelineVersion
        syncHistoryAvailability()
        if let target = project.sequences.first(where: { $0.id == sequenceID })
            ?? project.sequences.first {
            activate(target)
        }
        persistBridgeEdit()
    }

    private func refreshBridgeAssetDurations() {
        for (assetID, url) in assetURLs where assetDurations[assetID] == nil {
            let maxDuration = project.sequences
                .flatMap(\.tracks)
                .flatMap(\.clips)
                .filter { $0.assetID == assetID }
                .map(\.sourceRange.duration)
                .max()
            if let maxDuration, maxDuration > .zero {
                assetDurations[assetID] = maxDuration
            }
            if StillAssetSupport.isImage(url) {
                assetKinds[assetID] = .image
            }
        }
    }

    func persistBridgeEdit() {
        let document = ProjectDocument(
            project: project,
            assetURLs: assetURLs,
            durations: assetDurations,
            renderWidth: renderWidth,
            renderHeight: renderHeight
        )
        do {
            if let projectURL {
                try ProjectDocumentStore.save(document, to: projectURL)
                recentProjects = RecentProjectsStore.remember(projectURL)
                didSaveProjectExplicitly()
                succeed("AI 已更新时间线，并保存到 \(projectURL.lastPathComponent)。")
            } else if persistBridgeEdits {
                try autosaveStore.save(document)
                lastAutosavedProject = project
                lastAutosavedAssetURLs = assetURLs
                autosavedAt = .now
                succeed("AI 已更新时间线并自动保存；可在工程浏览器恢复，或另存为工程。")
            } else {
                succeed("AI 已更新时间线；可在剪辑页查看，用撤销还原。")
            }
        } catch {
            fail("AI 已更新时间线，但保存失败：\(error.localizedDescription)")
        }
    }

    /// Commits a native capability-center edit through the same atomic path
    /// used by mutating bridge tools: one undo snapshot, version bump,
    /// current sequence activation and immediate persistence. Native callers
    /// must re-check `bridgeTimelineVersion` right before calling this.
    @discardableResult
    func commitBottomLayerEdit(
        project newProject: Project,
        assets newAssets: [AssetID: URL]? = nil
    ) -> Int {
        let snapshot = Snapshot(project: project, selectedClipID: selectedClipID)
        undoStack.append(snapshot)
        redoStack.removeAll()
        project = newProject
        if let newAssets {
            assetURLs = newAssets
            refreshBridgeAssetDurations()
        }
        bridgeTimelineVersion += 1
        syncHistoryAvailability()
        if let target = project.sequences.first(where: { $0.id == sequenceID })
            ?? project.sequences.first {
            activate(target)
        }
        persistBridgeEdit()
        return bridgeTimelineVersion
    }
}
