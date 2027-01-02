import Darwin
import Foundation
import TimelineCore

public enum SemanticError: Error, Equatable, Sendable {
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

struct SearchPayload: Decodable {
    let matches: [SemanticMatch]
}

private struct RequestBody: Encodable {
    let method: String
    var path: String?
    var assetID: String?
    var transcribe: Bool?
    var embed: Bool?
    var query: String?
    var topK: Int?
    var excludeAssetIDs: [String]?
    var maxSpeakers: Int?
    var numSpeakers: Int?

    private enum CodingKeys: String, CodingKey {
        case method
        case path
        case assetID = "asset_id"
        case transcribe
        case embed
        case query
        case topK = "top_k"
        case excludeAssetIDs = "exclude_asset_ids"
        case maxSpeakers = "max_speakers"
        case numSpeakers = "num_speakers"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(method, forKey: .method)
        try container.encodeIfPresent(path, forKey: .path)
        try container.encodeIfPresent(assetID, forKey: .assetID)
        try container.encodeIfPresent(transcribe, forKey: .transcribe)
        try container.encodeIfPresent(embed, forKey: .embed)
        try container.encodeIfPresent(query, forKey: .query)
        try container.encodeIfPresent(topK, forKey: .topK)
        try container.encodeIfPresent(
            excludeAssetIDs,
            forKey: .excludeAssetIDs
        )
        try container.encodeIfPresent(maxSpeakers, forKey: .maxSpeakers)
        try container.encodeIfPresent(numSpeakers, forKey: .numSpeakers)
    }
}

/// Newline-delimited JSON client for the semantic sidecar over a Unix socket.
public final class SemanticClient {
    private let fileDescriptor: Int32
    private var buffer = Data()

    public init(socketPath: URL) throws {
        fileDescriptor = try Self.connect(path: socketPath)
    }

    deinit {
        Darwin.close(fileDescriptor)
    }

    public func ping() throws {
        _ = try perform(RequestBody(method: "ping"))
    }

    public func status() throws -> SemanticStatus {
        let data = try perform(RequestBody(method: "status"))
        return try Self.decode(SemanticStatus.self, from: data)
    }

    public func analyze(
        assetID: AssetID,
        path: URL,
        transcribe: Bool,
        embed: Bool
    ) throws -> SemanticAnalysis {
        let data = try perform(
            RequestBody(
                method: "analyze_asset",
                path: path.path,
                assetID: assetID.description,
                transcribe: transcribe,
                embed: embed
            )
        )
        return try Self.decode(SemanticAnalysis.self, from: data)
    }

    public func search(
        query: String,
        topK: Int,
        excluding assetIDs: [AssetID] = []
    ) throws -> [SemanticMatch] {
        let data = try perform(
            RequestBody(
                method: "search",
                query: query,
                topK: topK,
                excludeAssetIDs: assetIDs.map(\.description)
            )
        )
        return try Self.decode(SearchPayload.self, from: data).matches
    }

    /// Runs the sidecar's lightweight local speaker diarization baseline.
    ///
    /// `maxSpeakers` and `numSpeakers` must stay within `1...8`, and
    /// `numSpeakers` may not exceed `maxSpeakers`; out-of-range requests are
    /// rejected by the sidecar as `SemanticError.server(code: "invalid_request")`.
    public func diarize(
        assetID: AssetID? = nil,
        path: URL,
        maxSpeakers: Int = 4,
        numSpeakers: Int? = nil
    ) throws -> SpeakerDiarization {
        let data = try perform(
            RequestBody(
                method: "diarize",
                path: path.path,
                assetID: assetID?.description,
                maxSpeakers: maxSpeakers,
                numSpeakers: numSpeakers
            )
        )
        return try Self.decode(SpeakerDiarization.self, from: data)
    }

    public func shutdown() throws {
        _ = try perform(RequestBody(method: "shutdown"))
    }

    // MARK: - Transport

    /// Returns the raw `result` JSON, or nil when the response has no result.
    private func perform(_ body: RequestBody) throws -> Data {
        var payload = try JSONEncoder().encode(body)
        payload.append(0x0A)
        try writeAll(payload)
        let line = try readLine()
        let object = try? JSONSerialization.jsonObject(with: line)
        guard let json = object as? [String: Any] else {
            throw SemanticError.decoding("invalid response envelope")
        }
        if json["ok"] as? Bool == true {
            guard let result = json["result"], !(result is NSNull) else {
                return Data("{}".utf8)
            }
            guard JSONSerialization.isValidJSONObject(result),
                  let data = try? JSONSerialization.data(withJSONObject: result) else {
                throw SemanticError.decoding("invalid result payload")
            }
            return data
        }
        let error = json["error"] as? [String: Any]
        throw SemanticError.server(
            code: error?["code"] as? String ?? "error",
            message: error?["message"] as? String ?? "sidecar rejected the request"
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
                    throw SemanticError.transport(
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
                throw SemanticError.transport("sidecar closed the connection")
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
            throw SemanticError.decoding(
                "cannot decode \(T.self): \(error)"
            )
        }
    }

    private static func connect(path: URL) throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw SemanticError.unavailable(
                "socket() failed: \(String(cString: strerror(errno)))"
            )
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else {
            Darwin.close(descriptor)
            throw SemanticError.unavailable("socket path is too long")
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
            throw SemanticError.unavailable("connect failed: \(message)")
        }
        return descriptor
    }
}
