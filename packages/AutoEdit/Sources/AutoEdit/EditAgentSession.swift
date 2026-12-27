import EditTools
import Foundation
import TimelineCore

/// Runs one instruction, or a continuing conversation, against a copy of the
/// project. Every model turn is one atomic `ToolPlan`; failures roll back and
/// go back to the model as a tool result.
public final class EditAgentSession {
    let conversation: AgentConversation
    let configuration: EditAgentRequest
    let tools: [AgentToolDefinition]
    let hostToolRunner: AgentHostToolRunner
    var engine: ToolEngine
    var messages: [AgentMessage]
    var usage: AgentUsage = .zero
    var steps: [AgentStep] = []
    var stepCounter = 0
    var contextCompactions = 0
    var contextCharactersSaved = 0

    public init(request: EditAgentRequest, conversation: AgentConversation) {
        self.configuration = request
        self.conversation = conversation
        let runner = AgentHostToolRunner(context: request.hostTools ?? AgentHostToolContext())
        self.hostToolRunner = runner
        let catalogEntries: [ToolCatalog.Entry]
        switch request.mode {
        case .plan:
            catalogEntries = ToolCatalog.all.filter {
                EditAgentMode.planToolNames.contains($0.name)
            }
        case .onlyCut:
            catalogEntries = ToolCatalog.all.filter {
                EditAgentMode.onlyCutToolNames.contains($0.name)
            }
        case .cut:
            catalogEntries = ToolCatalog.all
        }
        let hostTools = request.mode == .plan
            ? runner.tools.filter { $0.name == "web_search" }
            : runner.tools
        self.tools = catalogEntries.map(AgentToolDefinition.init) + hostTools
        let hostToolLines = runner.promptLines.filter { line in
            hostTools.contains { line.hasPrefix("- \($0.name):") }
        }
        self.engine = ToolEngine(
            project: request.project,
            timelineVersion: request.timelineVersion
        )
        self.messages = [
            AgentMessage(
                role: .system,
                content: EditAgentPrompt.system(
                    tools: tools,
                    frameRate: request.frameRate,
                    maximumSteps: request.maxSteps,
                    hostToolLines: hostToolLines,
                    mode: request.mode,
                    onlyCutTargetID: request.targetClipID
                )
            )
        ]
    }

    public var project: Project {
        engine.project
    }

    public var timelineVersion: Int {
        engine.timelineVersion
    }

    public var transcript: [AgentMessage] {
        messages
    }

    public var accumulatedUsage: AgentUsage {
        usage
    }

    /// Sends one user instruction. The previous turns stay in the transcript, so
    /// "now make it faster" can rely on the edit that came before.
    public func send(_ instruction: String) throws -> EditAgentOutcome {
        steps = []
        appendUserTurn(instruction)
        var finish = try runTurns()
        var reviewRounds = 0
        if configuration.mode == .cut {
            while !finish.didReachLimit,
                  reviewRounds < configuration.maxReviewRounds {
                let findings = currentFindings()
                guard !findings.isEmpty else { break }
                messages.append(
                    AgentMessage(role: .user, content: reviewPrompt(findings: findings))
                )
                reviewRounds += 1
                finish = try runTurns()
            }
        }
        return outcome(
            summary: finish.summary,
            didReachLimit: finish.didReachLimit,
            reviewRounds: reviewRounds
        )
    }

    /// The same deterministic review the outcome reports, available between
    /// turns so the model can repair before the user sees the result.
    func currentFindings() -> [EditFinding] {
        guard let sequence = engine.project.sequences.first(
            where: { $0.id == configuration.sequenceID }
        ) else {
            return []
        }
        return StructuralEvaluator.findings(
            sequence: sequence,
            aspectRatio: configuration.aspectRatio,
            frameRate: configuration.frameRate,
            blueprint: configuration.blueprint
        )
    }

    func reviewPrompt(findings: [EditFinding]) -> String {
        var lines = ["A deterministic review of the timeline found problems:"]
        for finding in findings {
            let time = finding.timeSeconds.map {
                String(format: " at %.2fs", $0)
            } ?? ""
            lines.append(
                "- [\(finding.severity.rawValue)] \(finding.code.rawValue)\(time): "
                    + finding.message
            )
        }
        lines.append("")
        lines.append("Fix these with tools. If a finding cannot be fixed without")
        lines.append("new media, leave it and explain why in your final reply.")
        lines.append("Do not invent assets.")
        return lines.joined(separator: "\n")
    }

    private func appendUserTurn(_ instruction: String) {
        let cues = CueSheet.make(
            project: engine.project,
            sequenceID: configuration.sequenceID,
            assets: configuration.assets.map { (id: $0.id, label: $0.label) },
            frameRate: configuration.frameRate
        )
        let timeline = TimelineDigest.make(
            project: engine.project,
            sequenceID: configuration.sequenceID,
            timelineVersion: engine.timelineVersion
        )
        let mediaDigest = MediaUnderstanding.promptDigest(
            configuration.assets.map(MediaUnderstanding.digest)
        )
        messages.append(
            AgentMessage(
                role: .user,
                content: EditAgentPrompt.user(
                    instruction: instruction,
                    timeline: timeline,
                    cues: cues,
                    mediaDigest: mediaDigest
                )
            )
        )
    }

    private func runTurns() throws -> (summary: String, didReachLimit: Bool) {
        var repairs = 0
        for _ in 0..<configuration.maxSteps {
            compactContextIfNeeded()
            let result = try conversation.turn(
                messages: messages,
                tools: tools,
                onDelta: configuration.onDelta
            )
            usage += result.usage
            messages.append(result.message)
            if result.message.toolCalls.isEmpty {
                recordStep(result, calls: [], toolResult: nil)
                return (result.message.content ?? "", false)
            }
            switch apply(result) {
            case .applied:
                repairs = 0
            case let .rejected(error):
                repairs += 1
                if repairs > configuration.maxRepairRounds {
                    return ("Stopped after repeated tool failures: \(error.message)", true)
                }
                messages.append(
                    AgentMessage(role: .user, content: repairPrompt(error: error))
                )
            }
        }
        return ("Reached the \(configuration.maxSteps)-turn limit without a final summary.", true)
    }

    func recordStep(
        _ result: AgentTurnResult,
        calls: [AgentStepCall],
        toolResult: ToolResult?
    ) {
        steps.append(
            AgentStep(
                index: stepCounter,
                assistantText: result.message.content,
                calls: calls,
                toolResult: toolResult,
                usage: result.usage
            )
        )
        stepCounter += 1
    }
}

enum ApplyResult {
    case applied
    case rejected(ToolError)
}
