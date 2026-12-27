import EditTools
import Foundation
import TimelineCore

// Applying one model turn: resolve cues, run one atomic plan, feed the result
// back, and build the deterministic review of the final sequence.
extension EditAgentSession {
    enum Resolution {
        case success([ToolInvocation], [JSONValue])
        case failure(ToolError)
    }

    // swiftlint:disable:next function_body_length
    func apply(_ result: AgentTurnResult) -> ApplyResult {
        let calls = result.message.toolCalls
        if let rejection = rejectPlanModeMutation(result, calls: calls) {
            return rejection
        }
        if calls.contains(where: { hostToolRunner.handles($0.name) }) {
            return applyHostCalls(calls, result: result)
        }
        switch resolveCalls(calls) {
        case let .failure(error):
            appendToolErrors(calls, error: error, version: engine.timelineVersion)
            recordStep(
                result,
                calls: calls.map { stepCall($0, resolvedArguments: nil) },
                toolResult: nil
            )
            return .rejected(error)
        case let .success(invocations, arguments):
            if let rejection = rejectOnlyCutViolation(
                result,
                calls: calls,
                invocations: invocations,
                arguments: arguments
            ) {
                return rejection
            }
            let plan = ToolPlan(
                planID: UUID(),
                expectedTimelineVersion: engine.timelineVersion,
                invocations: invocations
            )
            let toolResult = engine.apply(plan)
            let stepCalls = zip(calls, arguments).map { call, resolved in
                stepCall(call, resolvedArguments: resolved)
            }
            recordStep(result, calls: stepCalls, toolResult: toolResult)
            let payload = Self.encode(toolResult)
            for call in calls {
                messages.append(
                    AgentMessage(
                        role: .tool,
                        content: payload,
                        toolCallID: call.id,
                        name: call.name
                    )
                )
            }
            if toolResult.isOK {
                return .applied
            }
            return .rejected(
                toolResult.error ?? ToolError(.internalError, "unknown failure")
            )
        }
    }

    private func rejectPlanModeMutation(
        _ result: AgentTurnResult,
        calls: [AgentToolCall]
    ) -> ApplyResult? {
        guard configuration.mode == .plan,
              let forbidden = calls.first(where: {
                  !EditAgentMode.planToolNames.contains($0.name)
              }) else {
            return nil
        }
        let error = ToolError(
            .invalidArgument,
            "Plan mode is read-only: \(forbidden.name) is not available. "
                + "Return a text plan without editing."
        )
        appendToolErrors(calls, error: error, version: engine.timelineVersion)
        recordStep(
            result,
            calls: calls.map { stepCall($0, resolvedArguments: nil) },
            toolResult: nil
        )
        return .rejected(error)
    }

    private func rejectOnlyCutViolation(
        _ result: AgentTurnResult,
        calls: [AgentToolCall],
        invocations: [ToolInvocation],
        arguments: [JSONValue]
    ) -> ApplyResult? {
        guard configuration.mode == .onlyCut else { return nil }
        let targetID = configuration.targetClipID
        var violation: String?
        for (call, invocation) in zip(calls, invocations) {
            guard EditAgentMode.onlyCutToolNames.contains(call.name) else {
                violation = "Only Cut mode is limited to the selected clip: "
                    + "\(call.name) is not available."
                break
            }
            if call.name == "get_timeline" { continue }
            guard let targetID,
                  OnlyCutScope.clipID(of: invocation) == targetID else {
                violation = "Only Cut mode can edit only clip "
                    + "\(targetID?.description ?? "(none)"); "
                    + "\(call.name) targeted another clip or no clip."
                break
            }
        }
        guard let violation else { return nil }
        let error = ToolError(.invalidArgument, violation)
        appendToolErrors(calls, error: error, version: engine.timelineVersion)
        recordStep(
            result,
            calls: zip(calls, arguments).map { call, resolved in
                stepCall(call, resolvedArguments: resolved)
            },
            toolResult: nil
        )
        return .rejected(error)
    }

    // swiftlint:disable:next function_body_length
    func applyHostCalls(
        _ calls: [AgentToolCall],
        result: AgentTurnResult
    ) -> ApplyResult {
        guard calls.allSatisfy({ hostToolRunner.handles($0.name) }) else {
            let error = ToolError(
                .invalidArgument,
                "Host tools (terminal/web_search) must be called in their own turn without timeline edits."
            )
            appendToolErrors(calls, error: error, version: engine.timelineVersion)
            recordStep(
                result,
                calls: calls.map { stepCall($0, resolvedArguments: nil) },
                toolResult: nil
            )
            return .rejected(error)
        }
        var firstError: ToolError?
        var lastResult: ToolResult?
        var stepCalls: [AgentStepCall] = []
        for call in calls {
            let toolResult = hostToolRunner.execute(
                tool: call.name,
                arguments: call.arguments,
                timelineVersion: engine.timelineVersion
            )
            stepCalls.append(stepCall(call, resolvedArguments: call.arguments))
            messages.append(
                AgentMessage(
                    role: .tool,
                    content: Self.encode(toolResult),
                    toolCallID: call.id,
                    name: call.name
                )
            )
            lastResult = toolResult
            if !toolResult.isOK, firstError == nil {
                firstError = toolResult.error
                    ?? ToolError(.internalError, "host tool failed")
            }
        }
        let stepResult: ToolResult?
        if let firstError {
            stepResult = ToolResult(
                isOK: false,
                timelineVersion: engine.timelineVersion,
                error: firstError
            )
        } else {
            stepResult = lastResult
        }
        recordStep(result, calls: stepCalls, toolResult: stepResult)
        if let firstError {
            return .rejected(firstError)
        }
        return .applied
    }

    func resolveCalls(_ calls: [AgentToolCall]) -> Resolution {
        let cues = CueSheet.make(
            project: engine.project,
            sequenceID: configuration.sequenceID,
            assets: configuration.assets.map { (id: $0.id, label: $0.label) },
            frameRate: configuration.frameRate
        )
        var invocations: [ToolInvocation] = []
        var arguments: [JSONValue] = []
        for call in calls {
            do {
                let resolved = try cues.resolve(tool: call.name, arguments: call.arguments)
                invocations.append(
                    try ToolInvocation.make(tool: call.name, arguments: resolved)
                )
                arguments.append(resolved)
            } catch let error as ToolError {
                return .failure(error)
            } catch {
                return .failure(ToolError(.invalidArgument, "\(error)"))
            }
        }
        return .success(invocations, arguments)
    }

    func appendToolErrors(
        _ calls: [AgentToolCall],
        error: ToolError,
        version: Int
    ) {
        let payload = Self.encode(
            ToolResult(isOK: false, timelineVersion: version, error: error)
        )
        for call in calls {
            messages.append(
                AgentMessage(
                    role: .tool,
                    content: payload,
                    toolCallID: call.id,
                    name: call.name
                )
            )
        }
    }

    func stepCall(
        _ call: AgentToolCall,
        resolvedArguments: JSONValue?
    ) -> AgentStepCall {
        AgentStepCall(
            id: call.id,
            tool: call.name,
            arguments: call.arguments,
            resolvedArguments: resolvedArguments
        )
    }

    func repairPrompt(error: ToolError) -> String {
        """
        The last tool call was rejected and the plan was rolled back: \(error.message)
        Re-read the timeline and cue sheet, then retry with corrected arguments.
        Do not repeat the same call.
        """
    }

    func outcome(
        summary: String,
        didReachLimit: Bool,
        reviewRounds: Int
    ) -> EditAgentOutcome {
        let sequence = engine.project.sequences.first { $0.id == configuration.sequenceID }
        let findings = sequence.map {
            StructuralEvaluator.findings(
                sequence: $0,
                aspectRatio: configuration.aspectRatio,
                frameRate: configuration.frameRate,
                blueprint: configuration.blueprint
            )
        } ?? []
        let score = sequence.map {
            StructuralEvaluator.evaluate(
                sequence: $0,
                context: EditScoreContext(
                    style: configuration.style,
                    pacing: configuration.pacing,
                    frameRate: configuration.frameRate,
                    beats: nil,
                    aspectRatio: configuration.aspectRatio,
                    blueprint: configuration.blueprint
                )
            )
        }
        return EditAgentOutcome(
            project: engine.project,
            timelineVersion: engine.timelineVersion,
            sequenceID: configuration.sequenceID,
            summary: summary,
            steps: steps,
            usage: usage,
            findings: findings,
            score: score,
            messages: messages,
            didReachLimit: didReachLimit,
            reviewRounds: reviewRounds,
            contextCompactions: contextCompactions,
            contextCharactersSaved: contextCharactersSaved
        )
    }

    static func encode(_ result: ToolResult) -> String {
        guard let data = try? JSONEncoder().encode(result),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"ok\":false,\"error\":{\"code\":\"internal_error\",\"message\":\"cannot encode result\"}}"
        }
        return text
    }
}
