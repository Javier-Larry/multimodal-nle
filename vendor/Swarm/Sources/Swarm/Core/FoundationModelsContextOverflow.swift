import Foundation

/// Detects Apple Foundation Models overflowing the on-device context window.
///
/// Typed OS 26/27 errors are mapped in ``FoundationModelsErrorMapping``. This
/// helper keeps a string fallback for hosts that only expose a description.
enum FoundationModelsContextOverflow: Sendable {
    static func matches(_ error: Error) -> Bool {
        // cut pro vendored patch: FoundationModelsErrorMapping is not vendored.
        return stringMatches(error)
    }

    static func map(_ error: Error) -> AgentError {
        // cut pro vendored patch: string-based fallback only.
        if error is CancellationError {
            return .cancelled
        }
        if stringMatches(error) {
            return .contextWindowExceeded(tokenCount: 0, limit: 0)
        }
        return .generationFailed(reason: error.localizedDescription)
    }

    static func stringMatches(_ error: Error) -> Bool {
        let text = "\(error.localizedDescription) \(String(describing: error))".lowercased()
        return text.contains("context size exceeded")
            || text.contains("exceededcontextwindowsize")
            || text.contains("exceeded context window")
    }
}
