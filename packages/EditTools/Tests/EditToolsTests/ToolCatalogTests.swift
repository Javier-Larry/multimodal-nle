import Foundation
import Testing
@testable import EditTools

@Suite("Tool catalog")
struct ToolCatalogTests {
    private static let spec = repositoryRoot()
        .appendingPathComponent("docs/spec/agent-tools.yaml")

    @Test("the catalog lists exactly the tools the engine can run")
    func coversEveryTool() {
        let names = Set(ToolCatalog.all.map(\.name))
        #expect(names.count == ToolCatalog.all.count)
        for name in names {
            #expect(ToolCatalog.isKnownTool(name), "\(name) is not executable")
            do {
                _ = try ToolInvocation.make(tool: name, arguments: .object([:]))
            } catch let error as ToolError {
                #expect(error.code == .invalidArgument)
                #expect(!error.message.contains("Unknown tool"))
            } catch {
                Issue.record("\(name) failed with \(error)")
            }
        }
        // Every dispatch case in ToolInvocation has a catalog entry.
        #expect(names.count == 29)
    }

    @Test("names, required arguments, and properties match the authoritative spec")
    func matchesSpec() throws {
        let text = try String(contentsOf: Self.spec, encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        let argumentBlocks = try Self.argumentBlocks(lines)
        let tools = try Self.toolArgumentReferences(lines)

        #expect(Set(tools.keys) == Set(ToolCatalog.all.map(\.name)))
        for entry in ToolCatalog.all {
            let block = try #require(argumentBlocks[tools[entry.name] ?? ""])
            let properties = try #require(Self.fields(entry.parameters)["properties"])
            guard case let .object(propertiesObject) = properties else {
                Issue.record("\(entry.name) properties is not an object")
                continue
            }
            #expect(
                Set(propertiesObject.keys) == block.properties,
                "\(entry.name) properties drifted"
            )
            let required = try #require(Self.fields(entry.parameters)["required"])
            guard case let .array(requiredArray) = required else {
                Issue.record("\(entry.name) required is not an array")
                continue
            }
            let requiredNames = Set(
                requiredArray.compactMap { value -> String? in
                    if case let .string(name) = value { return name }
                    return nil
                }
            )
            #expect(requiredNames == block.required, "\(entry.name) required drifted")
        }
    }

    @Test("function schemas are complete and serialisable")
    func functionSchemas() throws {
        let schemas = ToolCatalog.functionSchemas
        #expect(schemas.count == ToolCatalog.all.count)
        let data = try JSONEncoder().encode(schemas)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        guard case let .array(list) = decoded else {
            Issue.record("schemas did not round-trip as an array")
            return
        }
        for schema in list {
            guard case let .object(fields) = schema,
                  case let .string(kind)? = fields["type"],
                  case let .object(function)? = fields["function"],
                  case let .string(name)? = function["name"],
                  case let .string(description)? = function["description"],
                  case let .object(parameters)? = function["parameters"]
            else {
                Issue.record("schema is missing name, description, or parameters")
                continue
            }
            #expect(kind == "function")
            #expect(!name.isEmpty)
            #expect(description.count > 10)
            #expect(parameters["type"] != nil)
            #expect(parameters["properties"] != nil)
        }
    }

    @Test("the prompt summary names every tool once")
    func summary() {
        let lines = ToolCatalog.summaryLines
        #expect(lines.count == ToolCatalog.all.count)
        for line in lines {
            #expect(line.hasPrefix("- "))
            #expect(line.contains(": "))
        }
    }

    // MARK: - Minimal reader for the regular layout of agent-tools.yaml

    private struct ArgumentBlock {
        let required: Set<String>
        let properties: Set<String>
    }

    private static func fields(_ value: JSONValue) -> [String: JSONValue] {
        if case let .object(fields) = value { return fields }
        return [:]
    }

    private static func indentation(_ line: String) -> Int {
        line.prefix { $0 == " " }.count
    }

    private static func argumentBlocks(_ lines: [String]) throws -> [String: ArgumentBlock] {
        var blocks: [String: ArgumentBlock] = [:]
        var index = 0
        while index < lines.count {
            let line = lines[index]
            guard indentation(line) == 2, line.hasSuffix("_args:") else {
                index += 1
                continue
            }
            let key = String(line.dropFirst(2).dropLast(1))
            var required: Set<String> = []
            var properties: Set<String> = []
            index += 1
            var inProperties = false
            while index < lines.count {
                let current = lines[index]
                let indent = indentation(current)
                if !current.trimmingCharacters(in: .whitespaces).isEmpty, indent <= 2 {
                    break
                }
                if indent == 4, current.trimmingCharacters(in: .whitespaces).hasPrefix("required:") {
                    let list = current.trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: "required:", with: "")
                        .replacingOccurrences(of: "[", with: "")
                        .replacingOccurrences(of: "]", with: "")
                    required = Set(
                        list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    )
                }
                if indent == 4, current.trimmingCharacters(in: .whitespaces) == "properties:" {
                    inProperties = true
                    index += 1
                    continue
                }
                if inProperties {
                    if indent == 6, current.hasSuffix(":") {
                        properties.insert(
                            String(current.trimmingCharacters(in: .whitespaces).dropLast())
                        )
                    } else if indent <= 4 {
                        inProperties = false
                    }
                }
                index += 1
            }
            blocks[key] = ArgumentBlock(required: required, properties: properties)
        }
        return blocks
    }

    private static func toolArgumentReferences(_ lines: [String]) throws -> [String: String] {
        var references: [String: String] = [:]
        guard let start = lines.firstIndex(where: { $0 == "tools:" }) else {
            Issue.record("spec has no tools section")
            return [:]
        }
        var tool: String?
        for line in lines[(start + 1)...] {
            let indent = indentation(line)
            if indent == 0, !line.trimmingCharacters(in: .whitespaces).isEmpty {
                break
            }
            if indent == 2, line.hasSuffix(":") {
                tool = String(line.trimmingCharacters(in: .whitespaces).dropLast())
            }
            if let tool,
               line.contains("$ref: \"#/$defs/"),
               line.contains("_args\"") {
                let name = String(
                    line.trimmingCharacters(in: .whitespaces)
                        .replacingOccurrences(of: "$ref: \"#/$defs/", with: "")
                        .replacingOccurrences(of: "\"", with: "")
                )
                references[tool] = name
            }
        }
        return references
    }

    private static func repositoryRoot() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        return url
    }
}
