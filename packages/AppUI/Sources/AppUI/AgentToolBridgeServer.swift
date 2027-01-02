import Darwin
import Foundation

enum AgentToolBridgeError: LocalizedError {
    case socket(String)
    case bind(String)
    case listen

    var errorDescription: String? {
        switch self {
        case let .socket(message): "无法创建工具桥 socket：\(message)"
        case let .bind(message): "无法绑定工具桥 socket：\(message)"
        case .listen: "无法监听工具桥 socket。"
        }
    }
}

/// Private Unix-socket server that lets the bundled `nle-mcp` helper reach the
/// live timeline. It only exists in memory while the app is running and never
/// listens on TCP.
final class AgentToolBridgeServer: @unchecked Sendable {
    typealias Handler = @Sendable (Data) async -> Data

    private let queue = DispatchQueue(label: "com.multimodalnle.agent-bridge", qos: .userInitiated)
    private var serverFD: Int32 = -1
    private var path: String?
    private var handler: Handler?
    private var stopped = true

    func start(path: String, handler: @escaping Handler) throws {
        stop()
        let listenHandle = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard listenHandle >= 0 else {
            throw AgentToolBridgeError.socket(String(cString: strerror(errno)))
        }
        Darwin.unlink(path)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= capacity else {
            Darwin.close(listenHandle)
            throw AgentToolBridgeError.socket("socket 路径过长")
        }
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
                for (offset, byte) in bytes.enumerated() {
                    destination[offset] = byte
                }
            }
        }
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(listenHandle, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            let message = String(cString: strerror(errno))
            Darwin.close(listenHandle)
            throw AgentToolBridgeError.bind(message)
        }
        guard Darwin.listen(listenHandle, 8) == 0 else {
            Darwin.close(listenHandle)
            Darwin.unlink(path)
            throw AgentToolBridgeError.listen
        }
        Darwin.chmod(path, 0o600)
        self.path = path
        self.handler = handler
        serverFD = listenHandle
        stopped = false
        queue.async { [weak self] in
            self?.acceptLoop(descriptor: listenHandle)
        }
    }

    func stop() {
        stopped = true
        if serverFD >= 0 {
            Darwin.shutdown(serverFD, SHUT_RDWR)
            Darwin.close(serverFD)
            serverFD = -1
        }
        if let path {
            Darwin.unlink(path)
            self.path = nil
        }
        handler = nil
    }

    private func acceptLoop(descriptor: Int32) {
        while !stopped {
            let client = Darwin.accept(descriptor, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            let capturedHandler = handler
            Task.detached(priority: .userInitiated) {
                let request = Self.readLine(descriptor: client)
                let response: Data
                if let request, let capturedHandler {
                    response = await capturedHandler(request)
                } else {
                    response = Data("{\"ok\":false,\"error\":\"bad request\"}".utf8)
                }
                Self.writeLine(descriptor: client, data: response)
                Darwin.close(client)
            }
        }
    }

    private static func readLine(descriptor: Int32) -> Data? {
        var data = Data()
        var byte: UInt8 = 0
        while data.count < 8 * 1024 * 1024 {
            let count = withUnsafeMutablePointer(to: &byte) { pointer in
                Darwin.read(descriptor, pointer, 1)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }
            if byte == 0x0A { return data }
            data.append(byte)
        }
        return data.isEmpty ? nil : data
    }

    private static func writeLine(descriptor: Int32, data: Data) {
        var message = data
        message.append(0x0A)
        var sent = 0
        message.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while sent < raw.count {
                let count = Darwin.write(descriptor, base.advanced(by: sent), raw.count - sent)
                if count <= 0 {
                    if errno == EINTR { continue }
                    break
                }
                sent += count
            }
        }
    }
}
