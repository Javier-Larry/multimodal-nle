import Foundation

/// Machine-readable description of every tool the engine executes, shaped for
/// an LLM function-calling request.
///
/// `docs/spec/agent-tools.yaml` stays authoritative; `ToolCatalogTests` compares
/// this catalog with that file (tool names, required arguments, and property
/// names) so the two cannot drift silently.
public enum ToolCatalog {
    public struct Entry: Sendable {
        public let name: String
        public let summary: String
        public let description: String
        /// JSON Schema for the `arguments` object, references resolved.
        public let parameters: JSONValue
    }

    public static let all: [Entry] = load() + proEntries

    public static func entry(named name: String) -> Entry? {
        all.first { $0.name == name }
    }

    public static func isKnownTool(_ name: String) -> Bool {
        ToolInvocation.knownTools.contains(name)
    }

    /// OpenAI-style function tools: `{type, function: {name, description, parameters}}`.
    public static var functionSchemas: [JSONValue] {
        all.map { entry in
            .object([
                "type": .string("function"),
                "function": .object([
                    "name": .string(entry.name),
                    "description": .string(entry.description),
                    "parameters": entry.parameters
                ])
            ])
        }
    }

    /// One line per tool for the system prompt.
    public static var summaryLines: [String] {
        all.map { "- \($0.name): \($0.summary)" }
    }

    // MARK: - Loading

    private static func load() -> [Entry] {
        guard let data = catalogJSON.data(using: .utf8),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              case let .object(fields) = root,
              case let .object(definitions) = fields["defs"],
              case let .array(tools) = fields["tools"]
        else {
            return []
        }
        return tools.compactMap { tool in
            guard case let .object(toolFields) = tool,
                  case let .string(name) = toolFields["name"],
                  case let .string(summary) = toolFields["summary"],
                  case let .string(description) = toolFields["description"],
                  let parameters = toolFields["parameters"]
            else {
                return nil
            }
            return Entry(
                name: name,
                summary: summary,
                description: description,
                parameters: resolve(parameters, definitions: definitions, depth: 0)
            )
        }
    }

    private static func resolve(
        _ value: JSONValue,
        definitions: [String: JSONValue],
        depth: Int
    ) -> JSONValue {
        guard depth < 8 else { return value }
        switch value {
        case let .object(fields):
            if case let .string(name) = fields["$ref"] {
                return definitions[name].map {
                    resolve($0, definitions: definitions, depth: depth + 1)
                } ?? .object([:])
            }
            var resolved: [String: JSONValue] = [:]
            for (key, child) in fields {
                resolved[key] = resolve(child, definitions: definitions, depth: depth + 1)
            }
            return .object(resolved)
        case let .array(items):
            return .array(items.map { resolve($0, definitions: definitions, depth: depth + 1) })
        default:
            return value
        }
    }
}
