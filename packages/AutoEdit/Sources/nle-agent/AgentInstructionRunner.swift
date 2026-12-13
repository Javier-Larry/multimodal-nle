import AutoEdit
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Runs `nle-agent --instruction` against an existing project: the model edits
/// a copy, the harness exports it, and a trace records every tool call.
enum AgentInstructionRunner {
    enum RunError: Error, Equatable {
        case missingInstruction
        case missingInput
        case missingSequence
        case localProvider
    }

    struct Context {
        let options: AgentOptions
        let project: Project
        let sequence: Sequence
        let frameRate: RationalTime
        let assets: [AgentAsset]
        let assetURLs: [AssetID: URL]
        let settings: LLMProviderSettings
        let key: String
        let client: AgentClient
        let sidecar: AgentSidecar
    }

    @MainActor
    static func run(_ options: AgentOptions) async throws -> Int32 {
        guard let instruction = options.instruction else {
            throw RunError.missingInstruction
        }
        let context = try await prepare(options)
        defer { context.sidecar.stop() }
        print("指令：\(instruction)")
        print("工程：\(options.inputURL?.path ?? "") · \(context.assets.count) 个素材")
        let outcomes = try execute(instruction: instruction, context: context)
        guard let best = outcomes.first else {
            throw RunError.missingSequence
        }
        printOutcomes(outcomes, best: best)
        let review = try await review(best: best, context: context)
        if let review {
            print("视觉复审：\(review.summary)")
            for issue in review.critique?.issues ?? [] {
                print("  · \(issue)")
            }
        }
        let delivery = try await deliver(best: best, context: context)
        let report = makeReport(
            instruction: instruction,
            context: context,
            result: RunResult(
                outcomes: outcomes,
                best: best,
                review: review,
                delivery: delivery
            )
        )
        try write(report, to: options.reportURL)
        print("报告 \(options.reportURL.path)")
        AgentRunner.printProbe(delivery.probe)
        return report.passed ? 0 : 1
    }

    @MainActor
    private static func prepare(_ options: AgentOptions) async throws -> Context {
        guard let inputURL = options.inputURL else {
            throw RunError.missingInput
        }
        guard options.provider != .local else {
            throw RunError.localProvider
        }
        guard let key = ProcessInfo.processInfo.environment[options.apiKeyEnv],
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AgentRunError.missingKey(options.apiKeyEnv)
        }
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            throw AgentRunError.repoNotFound
        }
        let loaded = try ProjectDocumentStore.load(from: inputURL)
        let project = loaded.document.project
        let sequence = project.sequences.first { $0.id == project.rootSequenceID }
            ?? project.sequences.first
        guard let sequence else {
            throw RunError.missingSequence
        }
        let frameRate = sequence.frameRate ?? project.frameRate
        let assets = await makeAssets(loaded: loaded)
        let settings = LLMProviderSettings(
            kind: options.provider,
            model: options.model,
            baseURL: options.baseURL,
            includeImages: options.reviewFrames > 0
        )
        let sidecar = AgentSidecar(repoRoot: repoRoot)
        try sidecar.start()
        let client: AgentClient
        do {
            client = try sidecar.client()
        } catch {
            sidecar.stop()
            throw error
        }
        return Context(
            options: options,
            project: project,
            sequence: sequence,
            frameRate: frameRate,
            assets: assets,
            assetURLs: loaded.assets,
            settings: settings,
            key: key,
            client: client,
            sidecar: sidecar
        )
    }

    private static func execute(
        instruction: String,
        context: Context
    ) throws -> [EditAgentOutcome] {
        let conversation = CloudAgentConversation(
            client: context.client,
            provider: context.settings,
            apiKey: context.key,
            temperature: 0.3,
            maxOutputTokens: 1500
        )
        let request = EditAgentRequest(
            instruction: instruction,
            project: context.project,
            sequenceID: context.sequence.id,
            assets: context.assets,
            provider: context.settings,
            apiKey: context.key,
            frameRate: context.frameRate,
            style: context.options.style,
            pacing: context.options.pacing,
            maxSteps: 8,
            maxRepairRounds: 2,
            maxReviewRounds: 1,
            temperature: 0.3,
            maxOutputTokens: 1500,
            onDelta: { text in
                FileHandle.standardOutput.write(Data(text.utf8))
            }
        )
        let agent = EditAgent(conversation: conversation)
        if context.options.candidates > 1 {
            return try agent.candidates(request, count: context.options.candidates)
        }
        return [try agent.run(request)]
    }
}
