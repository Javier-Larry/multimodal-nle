import Foundation

/// Minimal JSON value used for flexible tool results.
///
/// Integers are preserved as integers so timeline times do not lose precision
/// when a project snapshot is embedded in a tool result.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if try container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .integer(value):
            try container.encode(value)
        case let .number(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }

    /// Encodes any `Encodable` value into the JSON value tree.
    public static func encoding(_ value: some Encodable) throws -> JSONValue {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }
}

/// Result envelope shared by every tool call.
public struct ToolResult: Codable, Equatable, Sendable {
    public let isOK: Bool
    public let timelineVersion: Int
    public let error: ToolError?
    public let result: JSONValue?

    public init(
        isOK: Bool,
        timelineVersion: Int,
        error: ToolError? = nil,
        result: JSONValue? = nil
    ) {
        self.isOK = isOK
        self.timelineVersion = timelineVersion
        self.error = error
        self.result = result
    }

    private enum CodingKeys: String, CodingKey {
        case isOK = "ok"
        case timelineVersion = "timeline_version"
        case error
        case result
    }
}
