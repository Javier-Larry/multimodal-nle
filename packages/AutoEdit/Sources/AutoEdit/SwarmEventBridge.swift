import Foundation
import Swarm

/// Bridge between Swarm's `ToolResult` and the AutoEdit runtime. This file
/// imports only Swarm so `ToolResult` resolves unambiguously (EditTools has its
/// own `ToolResult` and both modules are imported by the runtime files).
struct SwarmToolOutcome: Sendable {
    let succeeded: Bool
    let payload: String?
    let errorMessage: String?
}

enum SwarmEventBridge {
    static func toolOutcome(_ result: ToolResult) -> SwarmToolOutcome {
        guard result.isSuccess else {
            return SwarmToolOutcome(
                succeeded: false,
                payload: nil,
                errorMessage: result.errorMessage
            )
        }
        if case let .string(text) = result.output {
            return SwarmToolOutcome(succeeded: true, payload: text, errorMessage: nil)
        }
        return SwarmToolOutcome(succeeded: true, payload: nil, errorMessage: nil)
    }
}
