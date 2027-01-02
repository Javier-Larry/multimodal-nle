// swiftlint:disable function_body_length type_body_length
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Agent host tools")
struct AgentHostToolsTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-host-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true
        )
        return url
    }

    private func terminalRunner(
        directory: URL,
        allowNetwork: Bool = true
    ) -> AgentHostToolRunner {
        AgentHostToolRunner(
            context: AgentHostToolContext(
                sandboxDirectory: directory,
                allowNetwork: allowNetwork,
                download: { url, destination, _ in
                    let data = Data("LUT_3D_SIZE 2\n".utf8)
                    try data.write(to: destination)
                    return AgentDownloadedFile(
                        finalURL: url,
                        contentType: "text/plain",
                        bytes: data.count
                    )
                }
            )
        )
    }

    @Test("terminal parses curl and wget commands without a shell")
    func parserAcceptsDownloads() throws {
        let curl = try AgentTerminalCommandParser.parse(
            "curl -fsSL -o downloads/lut.cube https://93.184.216.34/lut.cube"
        )
        #expect(curl.outputPath == "downloads/lut.cube")
        #expect(curl.followRedirects)
        #expect(curl.url.absoluteString == "https://93.184.216.34/lut.cube")

        let wget = try AgentTerminalCommandParser.parse(
            "wget -q --output-document='my clip.mp4' https://93.184.216.34/v.mp4"
        )
        #expect(wget.outputPath == "my clip.mp4")
        #expect(wget.followRedirects)

        let direct = try AgentTerminalCommandParser.parse(
            "curl https://93.184.216.34/music.wav"
        )
        #expect(direct.outputPath == nil)
        #expect(!direct.followRedirects)
    }

    @Test("terminal rejects shell syntax, traversal and unsafe URLs")
    func parserRejectsUnsafeCommands() {
        let commands = [
            "rm -rf .",
            "curl https://93.184.216.34/a ; rm -rf /",
            "wget -O downloads/a.cube https://93.184.216.34/a.cube https://93.184.216.34/b.cube",
            "curl file:///etc/passwd",
            "curl -o - https://93.184.216.34/a.cube",
            "curl --data-binary x https://93.184.216.34/a.cube",
            "curl 'https://93.184.216.34/a.cube"
        ]
        for command in commands {
            #expect(throws: ToolError.self) {
                _ = try AgentTerminalCommandParser.parse(command)
            }
        }
        #expect(throws: ToolError.self) {
            _ = try AgentNetworkPolicy.validate(URL(string: "http://127.0.0.1/a")!)
        }
        #expect(throws: ToolError.self) {
            _ = try AgentNetworkPolicy.validate(URL(string: "http://10.0.0.2/a")!)
        }
        #expect(throws: ToolError.self) {
            _ = try AgentNetworkPolicy.validate(URL(string: "http://169.254.169.254/latest")!)
        }
        #expect(throws: ToolError.self) {
            _ = try AgentNetworkPolicy.validate(URL(string: "http://[::1]/a")!)
        }
        #expect(throws: ToolError.self) {
            _ = try AgentNetworkPolicy.validate(URL(string: "file:///etc/passwd")!)
        }
        #expect(throws: ToolError.self) {
            _ = try AgentNetworkPolicy.validate(URL(string: "http://user:pass@93.184.216.34/a")!)
        }
    }

    @Test("sandbox rejects symlink escapes and preserves arbitrary extensions")
    func sandboxRules() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let outside = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("link"),
            withDestinationURL: outside
        )
        let sandbox = try AgentProjectSandbox(directory: directory)
        #expect(throws: ToolError.self) {
            _ = try sandbox.resolve(relativePath: "link/escape.cube")
        }
        #expect(throws: ToolError.self) {
            _ = try sandbox.resolve(relativePath: "a/../b.cube")
        }
        #expect(throws: ToolError.self) {
            _ = try sandbox.resolve(relativePath: "/tmp/escape.cube")
        }
        #expect(throws: ToolError.self) {
            _ = try sandbox.resolve(relativePath: "~/.ssh/authorized_keys")
        }
        let target = try sandbox.resolve(relativePath: "luts/grade.cube")
        #expect(target.path.hasSuffix("/luts/grade.cube"))
        #expect(sandbox.relativePath(for: target) == "luts/grade.cube")
    }

    @Test("terminal tool saves .cube files in the project sandbox and deduplicates defaults")
    func terminalToolSavesFiles() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let runner = terminalRunner(directory: directory)
        let explicit = runner.execute(
            tool: "terminal",
            arguments: .object([
                "command": .string(
                    "curl -fsSL -o luts/night.cube https://93.184.216.34/night.cube"
                )
            ]),
            timelineVersion: 0
        )
        #expect(explicit.isOK)
        #expect(explicit.timelineVersion == 0)
        let payload = try #require(explicit.result)
        guard case let .object(fields) = payload else {
            Issue.record("expected object result")
            return
        }
        #expect(fields["path"] == .string("luts/night.cube"))
        #expect(fields["extension"] == .string("cube"))
        #expect(fields["bytes"] == .integer(14))
        let saved = directory.appendingPathComponent("luts/night.cube")
        #expect(FileManager.default.fileExists(atPath: saved.path))
        #expect(try String(contentsOf: saved, encoding: .utf8) == "LUT_3D_SIZE 2\n")

        let firstDefault = runner.execute(
            tool: "terminal",
            arguments: .object([
                "command": .string("curl https://93.184.216.34/poster.png")
            ]),
            timelineVersion: 0
        )
        let secondDefault = runner.execute(
            tool: "terminal",
            arguments: .object([
                "command": .string("curl https://93.184.216.34/poster.png")
            ]),
            timelineVersion: 0
        )
        #expect(firstDefault.isOK && secondDefault.isOK)
        #expect(firstDefault.result?.objectValue?["path"] == .string("downloads/poster.png"))
        #expect(secondDefault.result?.objectValue?["path"] == .string("downloads/poster-2.png"))
    }

    @Test("terminal tool refuses overwrite, disabled network and escaping paths")
    func terminalToolRefusesDangerousRequests() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let existing = directory.appendingPathComponent("existing.cube")
        try Data("keep".utf8).write(to: existing)
        let runner = terminalRunner(directory: directory)
        let overwrite = runner.execute(
            tool: "terminal",
            arguments: .object([
                "command": .string(
                    "curl -o existing.cube https://93.184.216.34/a.cube"
                )
            ]),
            timelineVersion: 0
        )
        #expect(!overwrite.isOK)
        #expect(try String(contentsOf: existing, encoding: .utf8) == "keep")

        let disabled = terminalRunner(directory: directory, allowNetwork: false)
        #expect(disabled.tools.isEmpty)
        let blocked = disabled.execute(
            tool: "terminal",
            arguments: .object([
                "command": .string("curl https://93.184.216.34/a.cube")
            ]),
            timelineVersion: 0
        )
        #expect(!blocked.isOK)
        #expect(!FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("downloads/a.cube").path
        ))
    }

    @Test("agent session runs terminal in its own turn without bumping timeline_version")
    func sessionRunsTerminal() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try makeAgentProject()
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_download",
                    "terminal",
                    .object([
                        "command": .string(
                            "curl -fsSL -o downloads/lut.cube https://93.184.216.34/lut.cube"
                        )
                    ])
                )
            ]),
            scriptedFinal("Downloaded the LUT.")
        ])
        let request = agentRequest(
            "下载一个 LUT 并说明路径",
            fixture: fixture,
            hostTools: AgentHostToolContext(
                sandboxDirectory: directory,
                allowNetwork: true,
                download: { url, destination, _ in
                    let data = Data("LUT".utf8)
                    try data.write(to: destination)
                    return AgentDownloadedFile(finalURL: url, bytes: data.count)
                }
            )
        )
        let outcome = try EditAgent(conversation: conversation).run(request)
        #expect(outcome.timelineVersion == 0)
        #expect(outcome.steps.count == 2)
        #expect(outcome.steps[0].toolResult?.isOK == true)
        let toolMessage = try #require(
            conversation.requests.last?.last { $0.role == .tool }
        )
        #expect(toolMessage.content?.contains("absolute_path") == true)
        #expect(toolMessage.content?.contains("lut.cube") == true)
        let system = try #require(conversation.requests.first?.first?.content)
        #expect(system.contains("terminal:"))
        #expect(system.contains("project-folder sandbox"))
    }

    @Test("web_search returns results, requires consent and stays separate from timeline edits")
    func sessionRunsWebSearch() throws {
        let fixture = try makeAgentProject()
        let search: AgentWebSearchHandler = { query in
            AgentWebSearchResult(
                query: query.query,
                results: [
                    AgentWebSearchHit(
                        title: "夜跑拍摄",
                        url: "https://93.184.216.34/night",
                        snippet: "摘要",
                        summary: "长摘要"
                    )
                ]
            )
        }
        let conversation = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_search",
                    "web_search",
                    .object([
                        "query": .string("城市夜跑"),
                        "count": .integer(2)
                    ])
                )
            ]),
            scriptedFinal("Found references.")
        ])
        let outcome = try EditAgent(conversation: conversation).run(
            agentRequest(
                "搜索夜跑参考",
                fixture: fixture,
                hostTools: AgentHostToolContext(
                    allowNetwork: true,
                    webSearch: search
                )
            )
        )
        #expect(outcome.timelineVersion == 0)
        let toolMessage = try #require(
            conversation.requests.last?.last { $0.role == .tool }
        )
        let data = Data((toolMessage.content ?? "").utf8)
        let toolResult = try JSONDecoder().decode(ToolResult.self, from: data)
        guard case let .object(payload)? = toolResult.result,
              case let .array(results)? = payload["results"],
              case let .object(first)? = results.first else {
            Issue.record("expected search results in tool result")
            return
        }
        #expect(first["url"] == .string("https://93.184.216.34/night"))
        #expect(payload["query"] == .string("城市夜跑"))

        let disabledConversation = ScriptedConversation([scriptedFinal("ok")])
        let disabledSession = EditAgentSession(
            request: agentRequest(
                "搜一下",
                fixture: fixture,
                hostTools: AgentHostToolContext(allowNetwork: false, webSearch: search)
            ),
            conversation: disabledConversation
        )
        #expect(!disabledSession.tools.contains { $0.name == "web_search" })
        #expect(!disabledSession.tools.contains { $0.name == "terminal" })

        let mixed = ScriptedConversation([
            scriptedTurn([
                scriptedToolCall(
                    "call_search",
                    "web_search",
                    .object(["query": .string("夜跑")])
                ),
                scriptedToolCall(
                    "call_marker",
                    "add_marker",
                    .object([
                        "sequence_id": .string("seq"),
                        "time": .object(["num": .integer(0), "den": .integer(30)]),
                        "name": .string("x")
                    ])
                )
            ]),
            scriptedFinal("skip")
        ])
        let mixedOutcome = try EditAgent(conversation: mixed).run(
            agentRequest(
                "搜索并标记",
                fixture: fixture,
                hostTools: AgentHostToolContext(allowNetwork: true, webSearch: search)
            )
        )
        #expect(mixedOutcome.timelineVersion == 0)
        #expect(mixedOutcome.project.sequences[0].markers.isEmpty)
    }

    @Test("Swift host tool definitions match the authoritative YAML schema")
    func schemaDrift() throws {
        let root = try #require(SemanticSidecar.locateRepoRoot())
        let path = root.appendingPathComponent("docs/spec/agent-tools.yaml")
        let text = try String(contentsOf: path, encoding: .utf8)
        #expect(text.contains("version: 8"))
        let body = try #require(text.range(of: "\nhost_tools:\n"))
        let tail = String(text[body.upperBound...])
        let end = tail.range(of: "\nmedia_tools:\n")?.lowerBound ?? tail.endIndex
        let section = String(tail[..<end])
        let names = section.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("  "), line.hasSuffix(":"), !line.hasPrefix("   ") else {
                return nil
            }
            let name = String(line.dropFirst(2).dropLast())
            return name == "description" ? nil : name
        }
        let runner = AgentHostToolRunner(
            context: AgentHostToolContext(
                sandboxDirectory: URL(fileURLWithPath: "/tmp"),
                allowNetwork: true,
                webSearch: { _ in AgentWebSearchResult(query: "", results: []) }
            )
        )
        #expect(names == ["terminal", "web_search"])
        #expect(runner.tools.map(\.name) == names)
        #expect(runner.tools[0].parameters.objectValue?["required"] == .array([.string("command")]))
        #expect(runner.tools[1].parameters.objectValue?["required"] == .array([.string("query")]))
    }
}

private extension JSONValue {
    var objectValue: [String: JSONValue]? {
        guard case let .object(fields) = self else { return nil }
        return fields
    }
}

// swiftlint:enable function_body_length type_body_length
