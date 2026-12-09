import Foundation
import TimelineCore

/// Headless document that applies tool calls with optimistic versioning.
///
/// Every mutation is atomic: on failure the project and version stay exactly
/// as they were. A plan is one transaction and increments the version once.
public struct ToolEngine: Sendable {
    public private(set) var project: Project
    public private(set) var timelineVersion: Int

    public init(project: Project, timelineVersion: Int = 0) {
        self.project = project
        self.timelineVersion = timelineVersion
    }

    public mutating func apply(_ call: ToolCall) -> ToolResult {
        if case let .getTimeline(args) = call.invocation {
            return readTimeline(args)
        }
        guard call.expectedTimelineVersion == timelineVersion else {
            return conflict(expected: call.expectedTimelineVersion)
        }

        do {
            let (updated, payload) = try perform(call.invocation, on: project)
            project = updated
            timelineVersion += 1
            return ToolResult(
                isOK: true,
                timelineVersion: timelineVersion,
                result: payload
            )
        } catch {
            return failure(error)
        }
    }

    public mutating func apply(_ plan: ToolPlan) -> ToolResult {
        guard plan.expectedTimelineVersion == timelineVersion else {
            return conflict(expected: plan.expectedTimelineVersion)
        }

        var working = project
        var payloads: [JSONValue] = []
        var didMutate = false
        do {
            for invocation in plan.invocations {
                if case let .getTimeline(args) = invocation {
                    payloads.append(try timelinePayload(args, project: working))
                    continue
                }
                let (updated, payload) = try perform(invocation, on: working)
                working = updated
                payloads.append(payload)
                didMutate = true
            }
        } catch {
            return failure(error)
        }

        project = working
        if didMutate {
            timelineVersion += 1
        }
        return ToolResult(
            isOK: true,
            timelineVersion: timelineVersion,
            result: .object(["calls": .array(payloads)])
        )
    }

    /// Decodes and applies one call. Decoding failures return
    /// `invalid_argument` instead of throwing at the transport boundary.
    public mutating func apply(callJSON data: Data) -> ToolResult {
        do {
            let call = try JSONDecoder().decode(ToolCall.self, from: data)
            return apply(call)
        } catch {
            return failure(error)
        }
    }

    public mutating func apply(planJSON data: Data) -> ToolResult {
        do {
            let plan = try JSONDecoder().decode(ToolPlan.self, from: data)
            return apply(plan)
        } catch {
            return failure(error)
        }
    }

    private func readTimeline(_ args: GetTimelineArgs) -> ToolResult {
        do {
            return ToolResult(
                isOK: true,
                timelineVersion: timelineVersion,
                result: try timelinePayload(args, project: project)
            )
        } catch {
            return failure(error)
        }
    }

    func timelinePayload(
        _ args: GetTimelineArgs,
        project: Project
    ) throws -> JSONValue {
        var payload: [String: JSONValue] = [
            "project": try JSONValue.encoding(project)
        ]
        if let sequenceID = args.sequenceID {
            guard let sequence = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw ToolError(.notFound, "Sequence \(sequenceID) not found.")
            }
            payload["sequence"] = try JSONValue.encoding(sequence)
        }
        return .object(payload)
    }

    func conflict(expected: Int) -> ToolResult {
        ToolResult(
            isOK: false,
            timelineVersion: timelineVersion,
            error: ToolError(
                .versionConflict,
                "Expected timeline version \(expected) but current version is \(timelineVersion)."
            )
        )
    }

    func failure(_ error: any Error) -> ToolResult {
        ToolResult(
            isOK: false,
            timelineVersion: timelineVersion,
            error: toolError(from: error)
        )
    }
}
