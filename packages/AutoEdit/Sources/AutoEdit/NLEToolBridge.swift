import EditTools
import Foundation
import TimelineCore

/// One MCP tool exposed to DeepSeek Harness. The app owns the schema; the
/// bundled `nle-mcp` helper only forwards JSON-RPC calls over a Unix socket.
public struct NLEToolDescriptor: Codable, Sendable {
    public let name: String
    public let description: String
    public let inputSchema: JSONValue

    public init(name: String, description: String, inputSchema: JSONValue) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}

/// Wire messages between the bundled stdio MCP helper and the running app.
public struct NLEToolBridgeRequest: Codable, Sendable {
    public let operation: String
    public let tool: String?
    public let arguments: JSONValue?

    public init(operation: String, tool: String? = nil, arguments: JSONValue? = nil) {
        self.operation = operation
        self.tool = tool
        self.arguments = arguments
    }

    private enum CodingKeys: String, CodingKey {
        case operation = "op"
        case tool
        case arguments
    }
}

public struct NLEToolBridgeResponse: Codable, Sendable {
    public let succeeded: Bool
    public let tools: [NLEToolDescriptor]?
    public let text: String?
    public let isError: Bool?
    public let error: String?

    public init(
        succeeded: Bool,
        tools: [NLEToolDescriptor]? = nil,
        text: String? = nil,
        isError: Bool? = nil,
        error: String? = nil
    ) {
        self.succeeded = succeeded
        self.tools = tools
        self.text = text
        self.isError = isError
        self.error = error
    }

    private enum CodingKeys: String, CodingKey {
        case succeeded = "ok"
        case tools
        case text
        case isError
        case error
    }
}

public struct NLEToolExecutionOutcome: Sendable {
    public let project: Project
    public let timelineVersion: Int
    public let result: EditTools.ToolResult
    public let mutated: Bool

    public init(
        project: Project,
        timelineVersion: Int,
        result: EditTools.ToolResult,
        mutated: Bool
    ) {
        self.project = project
        self.timelineVersion = timelineVersion
        self.result = result
        self.mutated = mutated
    }
}

public enum NLEToolBridge {
    /// Server instructions sent by `nle-mcp` during MCP initialization. DSH
    /// passes these to the agent so it understands the timeline contract
    /// before calling any tool.
    public static let serverInstructions = """
    你是 Multimodal NLE 的内置剪辑代理，运行在 DeepSeek Harness 中。\
    时间线工具通过本 MCP 服务器（工具名前缀 mcp__nle__）暴露；\
    所有时间线修改必须调用这些工具，不要试图直接编辑工程文件。

    工作流程：
    1. 先调用 mcp__nle__get_timeline 读取当前完整工程：sequences、tracks、clips、assets 和 timeline_version。
    2. 每个编辑工具都必须带 expected_timeline_version，值等于最近一次工具返回的 timeline_version。\
    成功修改会让版本加 1；失败会返回结构化 error，请按错误修正参数后重试，不要假装成功。
    3. 所有 asset_id / track_id / clip_id 都必须使用 get_timeline 返回的真实 UUID，禁止编造。
    4. 字幕和文字：用 insert_text_clip 创建，用 set_clip_text 改文案，用 set_clip_transform 调位置/缩放，\
    用 set_clip_color / set_clip_animation 等调样式和动画。字幕默认不要居中挡画面；\
    用户要求字体、字号、颜色、描边、底条或位置时，按可用字段明确设置并在时间线中验证。
    5. 下载 .cube LUT：用你自己的 shell/网络工具（需要用户批准）下载到项目目录，\
    再调用 set_clip_lut 指向真实存在的路径。不要编造 LUT 文件。
    6. 每次工具调用都会立即反映到应用的真实时间线，并进入应用的撤销栈；\
    用户可以在剪辑页查看，也可以撤销。完成后简洁说明改了什么、哪些没做到，不要夸大。
    7. 需要向用户确认时直接提问；涉及下载、联网或破坏性操作时先说明并获得批准。
    """

    public static func descriptors() -> [NLEToolDescriptor] {
        ToolCatalog.all.map { entry in
            NLEToolDescriptor(
                name: entry.name,
                description: "[\(entry.summary)] \(entry.description)",
                inputSchema: entry.parameters
            )
        }
    }

    public static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)) ?? Data("{}".utf8)
    }

    public static func responseData(_ response: NLEToolBridgeResponse) -> Data {
        encode(response)
    }

    // Decodes one bridge request and answers `list` locally or executes a
    // single timeline tool. The caller owns applying `outcome.project` to the
    // live timeline when `outcome.mutated` is true.
    // swiftlint:disable:next function_body_length
    public static func handle(
        _ data: Data,
        project: Project,
        timelineVersion: Int,
        sequenceID: SequenceID?
    ) -> (response: NLEToolBridgeResponse, outcome: NLEToolExecutionOutcome?) {
        let request: NLEToolBridgeRequest
        do {
            request = try JSONDecoder().decode(NLEToolBridgeRequest.self, from: data)
        } catch {
            return (
                NLEToolBridgeResponse(succeeded: false, error: "Invalid bridge request: \(error)"),
                nil
            )
        }
        switch request.operation {
        case "ping":
            return (NLEToolBridgeResponse(succeeded: true), nil)
        case "list":
            return (
                NLEToolBridgeResponse(
                    succeeded: true,
                    tools: descriptors(),
                    text: serverInstructions
                ),
                nil
            )
        case "call":
            guard let tool = request.tool, !tool.isEmpty else {
                return (NLEToolBridgeResponse(succeeded: false, error: "Missing tool name"), nil)
            }
            let arguments = request.arguments ?? .object([:])
            let outcome = execute(
                tool: tool,
                arguments: arguments,
                project: project,
                timelineVersion: timelineVersion,
                sequenceID: sequenceID
            )
            let encoded = encodeToolResult(outcome.result)
            return (
                NLEToolBridgeResponse(
                    succeeded: true,
                    text: encoded,
                    isError: !outcome.result.isOK
                ),
                outcome
            )
        default:
            return (
                NLEToolBridgeResponse(
                    succeeded: false,
                    error: "Unknown bridge op \(request.operation)"
                ),
                nil
            )
        }
    }

    // swiftlint:disable:next function_body_length
    public static func execute(
        tool: String,
        arguments: JSONValue,
        project: Project,
        timelineVersion: Int,
        sequenceID: SequenceID?
    ) -> NLEToolExecutionOutcome {
        guard ToolCatalog.entry(named: tool) != nil else {
            return failed(
                project: project,
                timelineVersion: timelineVersion,
                message: "Tool \(tool) is not available in this runtime."
            )
        }
        var object: [String: JSONValue]
        if case let .object(fields) = arguments {
            object = fields
        } else {
            return failed(
                project: project,
                timelineVersion: timelineVersion,
                message: "Tool arguments must be a JSON object."
            )
        }
        // Models occasionally omit the optimistic-lock field. Filling it with
        // the current version is safe: the authority still rejects any
        // explicitly stale version with version_conflict.
        if tool != "get_timeline", object["expected_timeline_version"] == nil {
            object["expected_timeline_version"] = .integer(Int64(timelineVersion))
        }
        // ToolPlan only checks its own top-level expected version; the version
        // carried in the model's tool arguments must be enforced here so an
        // explicitly stale call can never silently overwrite newer edits.
        if tool != "get_timeline",
           let rawVersion = object["expected_timeline_version"] {
            guard case let .integer(value) = rawVersion,
                  let expected = Int(exactly: value) else {
                return failed(
                    project: project,
                    timelineVersion: timelineVersion,
                    message: "expected_timeline_version must be an integer."
                )
            }
            guard expected == timelineVersion else {
                return conflict(
                    project: project,
                    timelineVersion: timelineVersion,
                    expected: expected
                )
            }
        }
        do {
            let invocation = try ToolInvocation.make(
                tool: tool,
                arguments: .object(object)
            )
            var engine = ToolEngine(project: project, timelineVersion: timelineVersion)
            let plan = ToolPlan(
                planID: UUID(),
                expectedTimelineVersion: timelineVersion,
                invocations: [invocation]
            )
            let result = engine.apply(plan)
            let mutated = result.isOK && engine.timelineVersion != timelineVersion
            return NLEToolExecutionOutcome(
                project: engine.project,
                timelineVersion: engine.timelineVersion,
                result: result,
                mutated: mutated
            )
        } catch {
            let message = (error as? ToolError)?.message ?? "\(error)"
            return failed(
                project: project,
                timelineVersion: timelineVersion,
                message: message
            )
        }
    }

    public static func encodeToolResult(_ result: EditTools.ToolResult) -> String {
        guard let data = try? JSONEncoder().encode(result),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"ok\":false,\"error\":{\"code\":\"internal_error\",\"message\":\"cannot encode result\"}}"
        }
        return text
    }

    private static func failed(
        project: Project,
        timelineVersion: Int,
        message: String
    ) -> NLEToolExecutionOutcome {
        let result = EditTools.ToolResult(
            isOK: false,
            timelineVersion: timelineVersion,
            error: ToolError(.invalidArgument, message)
        )
        return NLEToolExecutionOutcome(
            project: project,
            timelineVersion: timelineVersion,
            result: result,
            mutated: false
        )
    }

    private static func conflict(
        project: Project,
        timelineVersion: Int,
        expected: Int
    ) -> NLEToolExecutionOutcome {
        let result = EditTools.ToolResult(
            isOK: false,
            timelineVersion: timelineVersion,
            error: ToolError(
                .versionConflict,
                "Timeline version conflict: expected \(expected), current \(timelineVersion)."
            )
        )
        return NLEToolExecutionOutcome(
            project: project,
            timelineVersion: timelineVersion,
            result: result,
            mutated: false
        )
    }
}
