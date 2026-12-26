// swiftlint:disable file_length
import Darwin
import EditTools
import Foundation

public enum AgentClientError: Error, Equatable, Sendable {
    case unavailable(String)
    case transport(String)
    case server(code: String, message: String)
    case decoding(String)

    public var message: String {
        switch self {
        case let .unavailable(text), let .transport(text), let .decoding(text):
            text
        case let .server(code, message):
            "\(code): \(message)"
        }
    }
}

struct PlanWireRequest: Encodable {
    let method = "plan"
    let provider: ProviderWire
    let brief: BriefWire
    let media: [LLMMediaInput]
    let maxStoryboardFrames: Int

    private enum CodingKeys: String, CodingKey {
        case method
        case provider
        case brief
        case media
        case maxStoryboardFrames = "max_storyboard_frames"
    }
}

struct ProviderWire: Encodable {
    let kind: String
    let model: String
    let apiKey: String
    let baseURL: String?
    let includeImages: Bool

    private enum CodingKeys: String, CodingKey {
        case kind
        case model
        case apiKey = "api_key"
        case baseURL = "base_url"
        case includeImages = "include_images"
    }
}

struct BriefWire: Encodable {
    let title: String
    let style: String
    let pacing: String
    let targetDurationSeconds: Double
    let platform: String

    private enum CodingKeys: String, CodingKey {
        case title
        case style
        case pacing
        case targetDurationSeconds = "target_duration_seconds"
        case platform
    }
}

private struct StatusWireRequest: Encodable {
    let method = "status"
}

private struct PingWireRequest: Encodable {
    let method = "ping"
}

private struct ShutdownWireRequest: Encodable {
    let method = "shutdown"
}

private struct CheckWireRequest: Encodable {
    let method = "check"
    let provider: ProviderWire
}

private struct WebSearchWireRequest: Encodable {
    let method = "web_search"
    let apiKey: String
    let query: String
    let count: Int
    let needContent: Bool
    let baseURL: String?

    private enum CodingKeys: String, CodingKey {
        case method
        case apiKey = "api_key"
        case query
        case count
        case needContent = "need_content"
        case baseURL = "base_url"
    }
}

/// Newline-delimited JSON client for the agent sidecar. The API key is sent per
/// request from Keychain and is never written by the sidecar.
public final class AgentClient {
    private let fileDescriptor: Int32
    private var buffer = Data()

    public init(socketPath: URL) throws {
        fileDescriptor = try Self.connect(path: socketPath)
    }

    deinit {
        Darwin.close(fileDescriptor)
    }

    public func ping() throws {
        try send(PingWireRequest())
    }

    public func status() throws -> [String] {
        let data = try send(StatusWireRequest())
        struct Payload: Decodable {
            let providers: [String]
        }
        return try Self.decode(Payload.self, from: data).providers
    }

    /// Asks the sidecar to make one minimal request with the supplied key.
    /// Throws `AgentClientError.server` for a rejected key or provider error.
    public func check(
        provider: LLMProviderSettings,
        apiKey: String
    ) throws {
        _ = try send(CheckWireRequest(provider: Self.wire(provider, apiKey: apiKey)))
    }

    public func plan(
        brief: CreativeBrief,
        media: [LLMMediaInput],
        provider: LLMProviderSettings,
        apiKey: String,
        maxStoryboardFrames: Int
    ) throws -> LLMPlanResult {
        let request = PlanWireRequest(
            provider: ProviderWire(
                kind: provider.kind.rawValue,
                model: provider.model,
                apiKey: apiKey,
                baseURL: provider.baseURL.isEmpty ? nil : provider.baseURL,
                includeImages: provider.includeImages
            ),
            brief: BriefWire(
                title: brief.title,
                style: brief.style.rawValue,
                pacing: brief.pacing.rawValue,
                targetDurationSeconds: EditTime.seconds(brief.targetDuration),
                platform: brief.platform.rawValue
            ),
            media: media,
            maxStoryboardFrames: maxStoryboardFrames
        )
        let data = try send(request)
        return try Self.decode(LLMPlanResult.self, from: data)
    }

    public func shutdown() throws {
        try send(ShutdownWireRequest())
    }

    public func webSearch(
        query: AgentWebSearchQuery,
        apiKey: String,
        baseURL: String = "https://api.deepseek.com/v1"
    ) throws -> AgentWebSearchResult {
        let request = WebSearchWireRequest(
            apiKey: apiKey,
            query: query.query,
            count: query.count,
            needContent: query.needContent,
            baseURL: baseURL
        )
        let data = try send(request)
        return try Self.decode(AgentWebSearchResult.self, from: data)
    }

    // MARK: - Transport

    @discardableResult
    private func send<Body: Encodable>(_ body: Body) throws -> Data {
        var payload = try JSONEncoder().encode(body)
        payload.append(0x0A)
        try writeAll(payload)
        let line = try readLine()
        let object = try? JSONSerialization.jsonObject(with: line)
        guard let json = object as? [String: Any] else {
            throw AgentClientError.decoding("invalid response envelope")
        }
        if json["ok"] as? Bool == true {
            guard let raw = json["result"], !(raw is NSNull) else {
                return Data("{}".utf8)
            }
            guard JSONSerialization.isValidJSONObject(raw),
                  let data = try? JSONSerialization.data(withJSONObject: raw) else {
                throw AgentClientError.decoding("invalid result payload")
            }
            return data
        }
        let error = json["error"] as? [String: Any]
        throw AgentClientError.server(
            code: error?["code"] as? String ?? "error",
            message: error?["message"] as? String ?? "agent rejected the request"
        )
    }

    private func writeAll(_ data: Data) throws {
        var offset = 0
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while offset < data.count {
                let written = Darwin.write(
                    fileDescriptor,
                    base.advanced(by: offset),
                    data.count - offset
                )
                guard written > 0 else {
                    throw AgentClientError.transport(
                        "write failed: \(String(cString: strerror(errno)))"
                    )
                }
                offset += written
            }
        }
    }

    private func readLine() throws -> Data {
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[buffer.startIndex..<newline])
                buffer.removeSubrange(buffer.startIndex...newline)
                return line
            }
            var chunk = [UInt8](repeating: 0, count: 16_384)
            let count = chunk.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return 0 }
                return Darwin.read(fileDescriptor, base, raw.count)
            }
            guard count > 0 else {
                throw AgentClientError.transport("agent closed the connection")
            }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }

    private static func decode<T: Decodable>(
        _ type: T.Type,
        from data: Data
    ) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw AgentClientError.decoding("cannot decode \(T.self): \(error)")
        }
    }

    private static func connect(path: URL) throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw AgentClientError.unavailable(
                "socket() failed: \(String(cString: strerror(errno)))"
            )
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else {
            Darwin.close(descriptor)
            throw AgentClientError.unavailable("socket path is too long")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sock in
                Darwin.connect(
                    descriptor,
                    sock,
                    socklen_t(MemoryLayout<sockaddr_un>.size)
                )
            }
        }
        guard result == 0 else {
            let message = String(cString: strerror(errno))
            Darwin.close(descriptor)
            throw AgentClientError.unavailable("connect failed: \(message)")
        }
        return descriptor
    }
}

// MARK: - Tool loop turns and vision critique

struct TurnWireRequest: Encodable {
    let method = "turn"
    let provider: ProviderWire
    let messages: [AgentMessage]
    let tools: [AgentToolDefinition]
    let temperature: Double
    let maxOutputTokens: Int
    let stream: Bool

    private enum CodingKeys: String, CodingKey {
        case method
        case provider
        case messages
        case tools
        case temperature
        case maxOutputTokens = "max_output_tokens"
        case stream
    }
}

struct CritiqueFrameWire: Encodable {
    let path: String
    let label: String?
}

struct CritiqueWireRequest: Encodable {
    let method = "critique"
    let provider: ProviderWire
    let rubric: String
    let frames: [CritiqueFrameWire]
}

extension AgentClient {
    public func turn(
        messages: [AgentMessage],
        tools: [AgentToolDefinition],
        provider: LLMProviderSettings,
        apiKey: String,
        temperature: Double = 0.4,
        maxOutputTokens: Int = 1200
    ) throws -> AgentTurnResult {
        let request = TurnWireRequest(
            provider: Self.wire(provider, apiKey: apiKey),
            messages: messages,
            tools: tools,
            temperature: temperature,
            maxOutputTokens: maxOutputTokens,
            stream: false
        )
        let data = try send(request)
        return try Self.decode(AgentTurnResult.self, from: data)
    }

    public func streamTurn(
        messages: [AgentMessage],
        tools: [AgentToolDefinition],
        provider: LLMProviderSettings,
        apiKey: String,
        temperature: Double = 0.4,
        maxOutputTokens: Int = 1200,
        onDelta: @escaping @Sendable (String) -> Void
    ) throws -> AgentTurnResult {
        let request = TurnWireRequest(
            provider: Self.wire(provider, apiKey: apiKey),
            messages: messages,
            tools: tools,
            temperature: temperature,
            maxOutputTokens: maxOutputTokens,
            stream: true
        )
        var payload = try JSONEncoder().encode(request)
        payload.append(0x0A)
        try writeAll(payload)
        while true {
            let line = try readLine()
            let object = try? JSONSerialization.jsonObject(with: line)
            guard let json = object as? [String: Any] else {
                throw AgentClientError.decoding("invalid stream event")
            }
            switch json["event"] as? String {
            case "text_delta":
                if let text = json["text"] as? String {
                    onDelta(text)
                }
            case "done":
                guard let raw = json["result"], !(raw is NSNull) else {
                    throw AgentClientError.decoding("stream finished without a result")
                }
                return try Self.decode(
                    AgentTurnResult.self,
                    from: try Self.resultData(raw)
                )
            case "error":
                let error = json["error"] as? [String: Any]
                throw AgentClientError.server(
                    code: error?["code"] as? String ?? "error",
                    message: error?["message"] as? String ?? "agent stream failed"
                )
            default:
                throw AgentClientError.decoding("unknown stream event")
            }
        }
    }

    public func critique(
        rubric: String,
        frames: [(path: String, label: String?)],
        provider: LLMProviderSettings,
        apiKey: String
    ) throws -> AgentCritique {
        let request = CritiqueWireRequest(
            provider: Self.wire(provider, apiKey: apiKey),
            rubric: rubric,
            frames: frames.map { CritiqueFrameWire(path: $0.path, label: $0.label) }
        )
        let data = try send(request)
        return try Self.decode(AgentCritique.self, from: data)
    }

    /// Narrow two-phase blind council call: proposals never carry tools or
    /// timeline edits, and invalid proposal JSON is dropped by the sidecar.
    func council(_ request: CouncilWireRequest) throws -> CouncilWireResponse {
        let data = try send(request)
        return try Self.decode(CouncilWireResponse.self, from: data)
    }

    static func wire(_ provider: LLMProviderSettings, apiKey: String) -> ProviderWire {
        ProviderWire(
            kind: provider.kind.rawValue,
            model: provider.model,
            apiKey: apiKey,
            baseURL: provider.baseURL.isEmpty ? nil : provider.baseURL,
            includeImages: provider.includeImages
        )
    }

    static func resultData(_ raw: Any) throws -> Data {
        guard JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw) else {
            throw AgentClientError.decoding("invalid result payload")
        }
        return data
    }
}

// swiftlint:enable file_length
