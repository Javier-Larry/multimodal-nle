// swiftlint:disable file_length cyclomatic_complexity function_body_length identifier_name type_body_length
import Darwin
import EditTools
import Foundation

/// One validated curl/wget download command. Parsing is deliberately separate
/// from execution: no shell is started, no operator or variable expansion is
/// interpreted, and only the fields below ever reach the downloader.
struct AgentTerminalCommand: Equatable, Sendable {
    let url: URL
    let outputPath: String?
    let followRedirects: Bool
}

enum AgentTerminalCommandParser {
    static let maximumCommandLength = 4096
    static let maximumTokens = 32

    static func parse(_ raw: String) throws -> AgentTerminalCommand {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumCommandLength else {
            throw ToolError(.invalidArgument, "command must be 1...4096 characters")
        }
        guard !trimmed.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) && $0 != "\t"
        }) else {
            throw ToolError(.invalidArgument, "command contains control characters")
        }
        let tokens = try tokenize(trimmed)
        guard let executable = tokens.first else {
            throw ToolError(.invalidArgument, "empty command")
        }
        switch executable {
        case "curl":
            return try parseCurl(Array(tokens.dropFirst()))
        case "wget":
            return try parseWget(Array(tokens.dropFirst()))
        default:
            throw ToolError(
                .invalidArgument,
                "terminal only accepts curl or wget download commands"
            )
        }
    }

    static func tokenize(_ raw: String) throws -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var escaped = false
        var hasToken = false
        for character in raw {
            if escaped {
                current.append(character)
                escaped = false
                hasToken = true
                continue
            }
            if character == "\\", quote != "'" {
                escaped = true
                continue
            }
            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                hasToken = true
                continue
            }
            if character == "'" || character == "\"" {
                quote = character
                hasToken = true
                continue
            }
            if character.isWhitespace {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
                continue
            }
            current.append(character)
            hasToken = true
        }
        guard !escaped else {
            throw ToolError(.invalidArgument, "command ends with an escape character")
        }
        guard quote == nil else {
            throw ToolError(.invalidArgument, "command has an unclosed quote")
        }
        if hasToken {
            tokens.append(current)
        }
        guard tokens.count <= maximumTokens else {
            throw ToolError(.invalidArgument, "command has too many arguments")
        }
        return tokens
    }

    private static func parseCurl(_ raw: [String]) throws -> AgentTerminalCommand {
        var output: String?
        var remoteName = false
        var followRedirects = false
        var positionals: [String] = []
        var index = 0
        var endOfOptions = false
        while index < raw.count {
            let token = raw[index]
            index += 1
            if endOfOptions {
                positionals.append(token)
                continue
            }
            if token == "--" {
                endOfOptions = true
                continue
            }
            if token.hasPrefix("--") {
                let (name, inlineValue) = splitLongOption(token)
                switch name {
                case "--location":
                    followRedirects = true
                case "--silent", "--show-error", "--fail", "--create-dirs":
                    break
                case "--output":
                    let value = try optionValue(
                        inlineValue,
                        next: &index,
                        raw: raw,
                        name: name
                    )
                    output = try acceptOutput(value, existing: output)
                case "--remote-name":
                    remoteName = true
                default:
                    throw ToolError(.invalidArgument, "unsupported curl option \(name)")
                }
                continue
            }
            if token.hasPrefix("-"), token.count > 1 {
                var cursor = token.index(after: token.startIndex)
                while cursor < token.endIndex {
                    let flag = token[cursor]
                    cursor = token.index(after: cursor)
                    switch flag {
                    case "L":
                        followRedirects = true
                    case "s", "S", "f":
                        break
                    case "O":
                        remoteName = true
                    case "o":
                        let rest = String(token[cursor...])
                        let value: String
                        if rest.isEmpty {
                            guard index < raw.count else {
                                throw ToolError(.invalidArgument, "-o needs a path")
                            }
                            value = raw[index]
                            index += 1
                        } else {
                            value = rest
                        }
                        output = try acceptOutput(value, existing: output)
                        cursor = token.endIndex
                    default:
                        throw ToolError(
                            .invalidArgument,
                            "unsupported curl option -\(flag)"
                        )
                    }
                }
                continue
            }
            positionals.append(token)
        }
        if remoteName, output != nil {
            throw ToolError(.invalidArgument, "-o and -O cannot be combined")
        }
        let url = try singleURL(positionals)
        return AgentTerminalCommand(
            url: url,
            outputPath: output,
            followRedirects: followRedirects
        )
    }

    private static func parseWget(_ raw: [String]) throws -> AgentTerminalCommand {
        var output: String?
        var positionals: [String] = []
        var index = 0
        var endOfOptions = false
        while index < raw.count {
            let token = raw[index]
            index += 1
            if endOfOptions {
                positionals.append(token)
                continue
            }
            if token == "--" {
                endOfOptions = true
                continue
            }
            if token.hasPrefix("--") {
                let (name, inlineValue) = splitLongOption(token)
                switch name {
                case "--quiet", "--no-verbose":
                    break
                case "--output-document":
                    let value = try optionValue(
                        inlineValue,
                        next: &index,
                        raw: raw,
                        name: name
                    )
                    output = try acceptOutput(value, existing: output)
                default:
                    throw ToolError(.invalidArgument, "unsupported wget option \(name)")
                }
                continue
            }
            if token.hasPrefix("-"), token.count > 1 {
                var cursor = token.index(after: token.startIndex)
                while cursor < token.endIndex {
                    let flag = token[cursor]
                    cursor = token.index(after: cursor)
                    switch flag {
                    case "q":
                        break
                    case "O":
                        let rest = String(token[cursor...])
                        let value: String
                        if rest.isEmpty {
                            guard index < raw.count else {
                                throw ToolError(.invalidArgument, "-O needs a path")
                            }
                            value = raw[index]
                            index += 1
                        } else {
                            value = rest
                        }
                        output = try acceptOutput(value, existing: output)
                        cursor = token.endIndex
                    default:
                        throw ToolError(
                            .invalidArgument,
                            "unsupported wget option -\(flag)"
                        )
                    }
                }
                continue
            }
            positionals.append(token)
        }
        let url = try singleURL(positionals)
        return AgentTerminalCommand(
            url: url,
            outputPath: output,
            followRedirects: true
        )
    }

    private static func splitLongOption(_ token: String) -> (String, String?) {
        guard let equals = token.firstIndex(of: "=") else {
            return (token, nil)
        }
        let name = String(token[..<equals])
        let value = String(token[token.index(after: equals)...])
        return (name, value)
    }

    private static func optionValue(
        _ inline: String?,
        next index: inout Int,
        raw: [String],
        name: String
    ) throws -> String {
        if let inline {
            guard !inline.isEmpty else {
                throw ToolError(.invalidArgument, "\(name) needs a path")
            }
            return inline
        }
        guard index < raw.count else {
            throw ToolError(.invalidArgument, "\(name) needs a path")
        }
        let value = raw[index]
        index += 1
        return value
    }

    private static func acceptOutput(_ value: String, existing: String?) throws -> String {
        guard !value.isEmpty, value != "-" else {
            throw ToolError(.invalidArgument, "download output must be a file path")
        }
        guard existing == nil else {
            throw ToolError(.invalidArgument, "output path was specified twice")
        }
        return value
    }

    private static func singleURL(_ positionals: [String]) throws -> URL {
        guard positionals.count == 1 else {
            throw ToolError(
                .invalidArgument,
                "terminal download accepts exactly one URL"
            )
        }
        let raw = positionals[0]
        guard let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              let url = components.url
        else {
            throw ToolError(
                .invalidArgument,
                "only http/https URLs without credentials are allowed"
            )
        }
        return url
    }
}

/// The project folder is the only writable root. Relative paths are resolved
/// lexically and then checked against existing symlinks so a link inside the
/// project cannot redirect a download outside it.
struct AgentProjectSandbox: Sendable {
    let root: URL

    init(directory: URL) throws {
        let fileManager = FileManager.default
        let resolved = directory.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: resolved.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw ToolError(
                .notFound,
                "project folder sandbox is unavailable; save the project first"
            )
        }
        root = resolved
    }

    func resolve(relativePath: String) throws -> URL {
        let fileManager = FileManager.default
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.hasPrefix("~"),
              !relativePath.contains("\\"),
              !relativePath.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else {
            throw ToolError(.invalidArgument, "download path must stay inside the project folder")
        }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else {
            throw ToolError(.invalidArgument, "download path cannot escape the project folder")
        }
        var current = root
        for (index, part) in parts.enumerated() {
            let next = current.appendingPathComponent(part)
            if let values = try? next.resourceValues(forKeys: [.isSymbolicLinkKey]),
               values.isSymbolicLink == true {
                throw ToolError(
                    .invalidArgument,
                    "symlinks are not allowed in the project download sandbox"
                )
            }
            let exists = fileManager.fileExists(atPath: next.path)
            if exists, index < parts.count - 1 {
                var isDirectory: ObjCBool = false
                guard fileManager.fileExists(
                    atPath: next.path,
                    isDirectory: &isDirectory
                ), isDirectory.boolValue else {
                    throw ToolError(.invalidArgument, "download parent is not a directory")
                }
            }
            current = next
        }
        let target = current.standardizedFileURL
        guard isContained(target) else {
            throw ToolError(.invalidArgument, "download path escapes the project folder")
        }
        if fileManager.fileExists(atPath: target.path) {
            throw ToolError(
                .invalidArgument,
                "destination already exists; choose another filename"
            )
        }
        return target
    }

    func resolveUnique(relativePath: String) throws -> URL {
        do {
            return try resolve(relativePath: relativePath)
        } catch let error as ToolError {
            guard error.message.contains("already exists") else { throw error }
            let parts = relativePath.split(separator: "/").map(String.init)
            guard let baseName = parts.last else { throw error }
            let directory = parts.dropLast().joined(separator: "/")
            let baseURL = URL(fileURLWithPath: baseName)
            let stem = baseURL.deletingPathExtension().lastPathComponent
            let ext = baseURL.pathExtension
            for suffix in 2...999 {
                let name = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
                let candidate = directory.isEmpty ? name : "\(directory)/\(name)"
                if let url = try? resolve(relativePath: candidate) {
                    return url
                }
            }
            throw error
        }
    }

    func relativePath(for url: URL) -> String {
        let rootParts = root.pathComponents
        let parts = url.standardizedFileURL.pathComponents
        guard parts.count > rootParts.count,
              Array(parts.prefix(rootParts.count)) == rootParts else {
            return url.lastPathComponent
        }
        return parts.dropFirst(rootParts.count).joined(separator: "/")
    }

    private func isContained(_ url: URL) -> Bool {
        let rootParts = root.pathComponents
        let parts = url.pathComponents
        return parts.count > rootParts.count
            && Array(parts.prefix(rootParts.count)) == rootParts
    }
}

/// Network policy shared by the downloader and its redirect handler. It blocks
/// non-HTTP schemes, credential-bearing URLs, loopback/private/link-local
/// destinations, and metadata endpoints so the agent cannot use downloads to
/// probe local services.
enum AgentNetworkPolicy {
    static let maximumBytes = 1_073_741_824

    static func validate(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty,
              url.user == nil,
              url.password == nil
        else {
            throw ToolError(.invalidArgument, "only http/https URLs without credentials are allowed")
        }
        let lower = host.lowercased()
        if lower == "localhost"
            || lower.hasSuffix(".localhost")
            || lower.hasSuffix(".local")
            || lower.hasSuffix(".internal") {
            throw ToolError(.invalidArgument, "downloads to local hostnames are blocked")
        }
        if let ip = ipAddress(lower) {
            if isBlocked(ip) {
                throw ToolError(.invalidArgument, "downloads to private or local addresses are blocked")
            }
            return
        }
        try validateResolved(host: lower)
    }

    private static func validateResolved(host: String) throws {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else {
            throw ToolError(.invalidArgument, "cannot resolve download host \(host)")
        }
        defer { freeaddrinfo(result) }
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let info = cursor {
            if let address = info.pointee.ai_addr {
                let family = info.pointee.ai_family
                let length = Int(info.pointee.ai_addrlen)
                if let bytes = addressBytes(address, family: family, length: length),
                   isBlocked(bytes) {
                    throw ToolError(
                        .invalidArgument,
                        "download host resolves to a private or local address"
                    )
                }
            }
            cursor = info.pointee.ai_next
        }
    }

    private static func addressBytes(
        _ address: UnsafePointer<sockaddr>,
        family: Int32,
        length: Int
    ) -> (family: Int32, bytes: [UInt8])? {
        if family == AF_INET, length >= MemoryLayout<sockaddr_in>.size {
            let pointer = UnsafeRawPointer(address)
                .assumingMemoryBound(to: sockaddr_in.self)
            var addr = pointer.pointee.sin_addr
            return (
                AF_INET,
                withUnsafeBytes(of: &addr) { Array($0) }
            )
        }
        if family == AF_INET6, length >= MemoryLayout<sockaddr_in6>.size {
            let pointer = UnsafeRawPointer(address)
                .assumingMemoryBound(to: sockaddr_in6.self)
            var addr = pointer.pointee.sin6_addr
            return (
                AF_INET6,
                withUnsafeBytes(of: &addr) { Array($0) }
            )
        }
        return nil
    }

    private static func ipAddress(_ host: String) -> (family: Int32, bytes: [UInt8])? {
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 {
            return (AF_INET, withUnsafeBytes(of: &v4) { Array($0) })
        }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            return (AF_INET6, withUnsafeBytes(of: &v6) { Array($0) })
        }
        return nil
    }

    static func isBlocked(_ address: (family: Int32, bytes: [UInt8])) -> Bool {
        if address.family == AF_INET, address.bytes.count == 4 {
            let b = address.bytes
            if b[0] == 0 || b[0] == 10 || b[0] == 127 || b[0] >= 224 {
                return true
            }
            if b[0] == 169 && b[1] == 254 {
                return true
            }
            if b[0] == 172 && (16...31).contains(b[1]) {
                return true
            }
            if b[0] == 192 && b[1] == 168 {
                return true
            }
            if b[0] == 100 && (64...127).contains(b[1]) {
                return true
            }
            if b[0] == 198 && (b[1] == 18 || b[1] == 19) {
                return true
            }
            return false
        }
        if address.family == AF_INET6, address.bytes.count == 16 {
            let b = address.bytes
            if b.allSatisfy({ $0 == 0 }) {
                return true
            }
            if b.prefix(15).allSatisfy({ $0 == 0 }) && b[15] == 1 {
                return true
            }
            if b[0] == 0xfc || b[0] == 0xfd {
                return true
            }
            if b[0] == 0xfe && (b[1] & 0xc0) == 0x80 {
                return true
            }
            if b[0] == 0xff {
                return true
            }
            if b.prefix(10).allSatisfy({ $0 == 0 }), b[10] == 0xff, b[11] == 0xff {
                let v4: (family: Int32, bytes: [UInt8]) = (AF_INET, Array(b[12...15]))
                return isBlocked(v4)
            }
            return false
        }
        return true
    }
}

final class AgentDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let temporaryURL: URL
    let followRedirects: Bool
    let maximumBytes: Int
    var semaphore: DispatchSemaphore?
    private(set) var finalURL: URL?
    private(set) var contentType: String?
    private var fileHandle: FileHandle?
    private var bytesWritten = 0
    private var redirectCount = 0
    private var failure: ToolError?

    init(temporaryURL: URL, followRedirects: Bool, maximumBytes: Int) {
        self.temporaryURL = temporaryURL
        self.followRedirects = followRedirects
        self.maximumBytes = maximumBytes
    }

    func finish() throws {
        try? fileHandle?.close()
        fileHandle = nil
        if let failure {
            throw failure
        }
        guard FileManager.default.fileExists(atPath: temporaryURL.path) else {
            throw ToolError(.internalError, "download produced no file")
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            failure = ToolError(.invalidArgument, "download response is not HTTP")
            completionHandler(.cancel)
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            failure = ToolError(.invalidArgument, "download failed with HTTP \(http.statusCode)")
            completionHandler(.cancel)
            return
        }
        if http.expectedContentLength > 0,
           http.expectedContentLength > Int64(maximumBytes) {
            failure = ToolError(.invalidArgument, "download exceeds 1 GiB limit")
            completionHandler(.cancel)
            return
        }
        finalURL = http.url
        contentType = http.mimeType
        do {
            try FileManager.default.createDirectory(
                at: temporaryURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            guard FileManager.default.createFile(
                atPath: temporaryURL.path,
                contents: nil
            ) else {
                throw ToolError(.internalError, "cannot create sandbox temp file")
            }
            fileHandle = try FileHandle(forWritingTo: temporaryURL)
            completionHandler(.allow)
        } catch {
            failure = ToolError(.internalError, "cannot create sandbox temp file")
            completionHandler(.cancel)
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        guard failure == nil else { return }
        bytesWritten += data.count
        if bytesWritten > maximumBytes {
            failure = ToolError(.invalidArgument, "download exceeds 1 GiB limit")
            dataTask.cancel()
            return
        }
        do {
            try fileHandle?.write(contentsOf: data)
        } catch {
            failure = ToolError(.internalError, "cannot write sandbox download file")
            dataTask.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        try? fileHandle?.close()
        fileHandle = nil
        if failure == nil, let error {
            let code = (error as NSError).code
            if code != NSURLErrorCancelled {
                failure = ToolError(.internalError, "download failed: \(error.localizedDescription)")
            } else {
                failure = ToolError(.internalError, "download cancelled")
            }
        }
        semaphore?.signal()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        redirectCount += 1
        guard followRedirects, redirectCount <= 5, let url = request.url,
              (try? AgentNetworkPolicy.validate(url)) != nil else {
            failure = ToolError(
                .invalidArgument,
                followRedirects
                    ? "redirect target is blocked or too many redirects"
                    : "redirect blocked; pass -L to follow validated redirects"
            )
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

enum AgentURLSessionDownloader {
    static func download(
        url: URL,
        to destination: URL,
        followRedirects: Bool
    ) throws -> AgentDownloadedFile {
        try AgentNetworkPolicy.validate(url)
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(
                ".\(destination.lastPathComponent).\(UUID().uuidString).part"
            )
        let delegate = AgentDownloadDelegate(
            temporaryURL: temporary,
            followRedirects: followRedirects,
            maximumBytes: AgentNetworkPolicy.maximumBytes
        )
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: queue
        )
        let semaphore = DispatchSemaphore(value: 0)
        delegate.semaphore = semaphore
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("MultimodalNLE/1.0", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request)
        task.resume()
        let waited = semaphore.wait(timeout: .now() + 300)
        session.finishTasksAndInvalidate()
        if waited == .timedOut {
            task.cancel()
            try? FileManager.default.removeItem(at: temporary)
            throw ToolError(.internalError, "download timed out")
        }
        do {
            try delegate.finish()
            let attributes = try FileManager.default.attributesOfItem(
                atPath: temporary.path
            )
            let bytes = (attributes[.size] as? NSNumber)?.intValue ?? 0
            guard !FileManager.default.fileExists(atPath: destination.path) else {
                throw ToolError(.invalidArgument, "destination already exists")
            }
            try FileManager.default.moveItem(at: temporary, to: destination)
            return AgentDownloadedFile(
                finalURL: delegate.finalURL ?? url,
                contentType: delegate.contentType,
                bytes: bytes
            )
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            if let toolError = error as? ToolError {
                throw toolError
            }
            throw ToolError(.internalError, "download failed: \(error.localizedDescription)")
        }
    }
}

// swiftlint:enable file_length cyclomatic_complexity function_body_length identifier_name type_body_length
