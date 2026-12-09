import Foundation

/// A structured tool failure. Codes are stable; messages are for the model.
public struct ToolError: Error, Codable, Equatable, Sendable {
    public enum Code: String, Codable, Sendable {
        case invalidArgument = "invalid_argument"
        case notFound = "not_found"
        case versionConflict = "version_conflict"
        case invariantViolation = "invariant_violation"
        case internalError = "internal_error"
    }

    public let code: Code
    public let message: String

    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }
}
