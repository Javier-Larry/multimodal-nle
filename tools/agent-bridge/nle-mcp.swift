import Darwin
import Foundation

// Stdio MCP server bundled with the NLE app. It deliberately has no package
// dependencies: all tool schemas and execution live in the running app, which
// this helper reaches over a private Unix socket. That keeps the DSH process
// decoupled from Swift concurrency and lets every tool call see the user's live
// timeline.

let fallbackInstructions = """
你是 Multimodal NLE 的内置剪辑代理，运行在 DeepSeek Harness 中。\
时间线工具通过本 MCP 服务器（工具名前缀 mcp__nle__）暴露。先调用 get_timeline \
读取当前工程和 timeline_version；每个编辑工具都必须带 expected_timeline_version，\
并使用 get_timeline 返回的真实 UUID。所有修改会立即进入应用的真实时间线和撤销栈。
"""

func socketPathFromArguments() -> String {
    let args = CommandLine.arguments
    if let index = args.firstIndex(of: "--socket"), index + 1 < args.count {
        return args[index + 1]
    }
    return ProcessInfo.processInfo.environment["NLE_TOOL_SOCKET"]
        ?? "/tmp/multimodal-nle-tools-\(getuid()).sock"
}

let socketPath = socketPathFromArguments()

func parseJSON(_ data: Data) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

func writeJSONLine(_ object: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: []),
          let line = String(data: data, encoding: .utf8) else {
        return
    }
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

func connectUnixSocket(_ path: String) -> Int32? {
    let socketHandle = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard socketHandle >= 0 else { return nil }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    let bytes = Array(path.utf8CString)
    guard bytes.count <= capacity else {
        Darwin.close(socketHandle)
        return nil
    }
    withUnsafeMutablePointer(to: &address.sun_path) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
            for (offset, byte) in bytes.enumerated() {
                destination[offset] = byte
            }
        }
    }
    let result = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
            Darwin.connect(socketHandle, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard result == 0 else {
        Darwin.close(socketHandle)
        return nil
    }
    return socketHandle
}

func callApp(_ payload: [String: Any]) -> [String: Any]? {
    guard let request = try? JSONSerialization.data(withJSONObject: payload, options: []),
          let socketHandle = connectUnixSocket(socketPath) else {
        return nil
    }
    defer { Darwin.close(socketHandle) }
    var message = request
    message.append(0x0A)
    var sent = 0
    message.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        while sent < raw.count {
            let count = Darwin.write(socketHandle, base.advanced(by: sent), raw.count - sent)
            if count <= 0 { break }
            sent += count
        }
    }
    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 65_536)
    while true {
        let count = Darwin.read(socketHandle, &buffer, buffer.count)
        if count <= 0 { break }
        response.append(contentsOf: buffer[0..<count])
        if response.contains(0x0A) { break }
    }
    let line: Data
    if let newline = response.firstIndex(of: 0x0A) {
        line = Data(response[..<newline])
    } else {
        line = response
    }
    return parseJSON(line)
}

func errorResponse(_ id: Any?, _ code: Int, _ message: String) -> [String: Any] {
    var response: [String: Any] = [
        "jsonrpc": "2.0",
        "error": ["code": code, "message": message]
    ]
    if let id {
        response["id"] = id
    } else {
        response["id"] = NSNull()
    }
    return response
}

func successResponse(_ id: Any?, _ result: Any) -> [String: Any] {
    ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result]
}

func toolErrorText(_ message: String, id: Any?) -> [String: Any] {
    successResponse(
        id,
        [
            "content": [["type": "text", "text": message]],
            "isError": true
        ]
    )
}

// swiftlint:disable:next cyclomatic_complexity function_body_length
func handleMessage(_ message: [String: Any]) {
    let id = message["id"]
    guard let method = message["method"] as? String else { return }
    let params = message["params"] as? [String: Any] ?? [:]
    if id == nil && method.hasPrefix("notifications/") {
        return
    }
    switch method {
    case "initialize":
        let requested = params["protocolVersion"] as? String ?? "2025-06-18"
        var result: [String: Any] = [
            "protocolVersion": requested,
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": ["name": "nle-tools", "version": "0.1.0"]
        ]
        if let app = callApp(["op": "list"]) {
            if let instructions = app["text"] as? String, !instructions.isEmpty {
                result["instructions"] = instructions
            }
        }
        if result["instructions"] == nil {
            result["instructions"] = fallbackInstructions
        }
        writeJSONLine(successResponse(id, result))
    case "ping":
        writeJSONLine(successResponse(id, [String: Any]()))
    case "tools/list":
        guard let app = callApp(["op": "list"]),
              let tools = app["tools"] as? [[String: Any]] else {
            writeJSONLine(toolErrorText("多模态 NLE 工具桥未连接。请确认 MultimodalNLE 应用仍在运行。", id: id))
            return
        }
        writeJSONLine(successResponse(id, ["tools": tools]))
    case "tools/call":
        let name = params["name"] as? String ?? ""
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        guard let app = callApp([
            "op": "call",
            "tool": name,
            "arguments": arguments
        ]) else {
            writeJSONLine(toolErrorText("多模态 NLE 工具桥未连接，工具 \(name) 没有执行。", id: id))
            return
        }
        if let succeeded = app["ok"] as? Bool, !succeeded {
            let error = app["error"] as? String ?? "工具桥返回错误。"
            writeJSONLine(toolErrorText(error, id: id))
            return
        }
        let text = app["text"] as? String ?? "{}"
        let isError = app["isError"] as? Bool ?? false
        writeJSONLine(successResponse(
            id,
            [
                "content": [["type": "text", "text": text]],
                "isError": isError
            ]
        ))
    default:
        if id != nil {
            writeJSONLine(errorResponse(id, -32601, "Method not found: \(method)"))
        }
    }
}

var input = Data()
while true {
    let chunk = FileHandle.standardInput.availableData
    if chunk.isEmpty { break }
    input.append(chunk)
    while let newline = input.firstIndex(of: 0x0A) {
        let line = Data(input[input.startIndex..<newline])
        input.removeSubrange(input.startIndex...newline)
        if let message = parseJSON(line) {
            handleMessage(message)
        }
    }
}
