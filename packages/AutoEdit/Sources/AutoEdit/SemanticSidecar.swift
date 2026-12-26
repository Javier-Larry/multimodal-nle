import Darwin
import Foundation

public enum SemanticSidecarError: Error, Equatable, Sendable {
    case repoNotFound
    case servicesMissing(URL)
    case launchFailed(String)
    case notReady(String)
}

/// Launches and stops the Python semantic sidecar for CLI/demo use.
///
/// The app layer will own the process later; keeping it here makes the headless
/// P2 loop runnable without any app or global installation.
public final class SemanticSidecar {
    public let repoRoot: URL
    public let socketPath: URL
    private let cacheDirectory: URL
    private let logURL: URL
    private var process: Process?

    public init(repoRoot: URL) {
        self.repoRoot = repoRoot
        self.socketPath = repoRoot
            .appendingPathComponent("tools/.cache/run/semantic.sock")
        self.cacheDirectory = repoRoot
            .appendingPathComponent("tools/.cache/semantic")
        self.logURL = repoRoot
            .appendingPathComponent("tools/.cache/logs/semantic.log")
    }

    public static func locateRepoRoot(
        from start: URL = URL(
            fileURLWithPath: FileManager.default.currentDirectoryPath
        )
    ) -> URL? {
        var candidates = [start]
        candidates.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        )
        candidates.append(Bundle.main.bundleURL)
        if let executable = Bundle.main.executableURL {
            candidates.append(executable)
        }
        for candidate in candidates {
            if let root = walkUpToMarker(from: candidate) {
                return root
            }
        }
        return nil
    }

    private static func walkUpToMarker(from start: URL) -> URL? {
        var current = start.standardizedFileURL
        if !current.hasDirectoryPath {
            current.deleteLastPathComponent()
        }
        while true {
            let marker = current.appendingPathComponent("AGENTS.md")
            if FileManager.default.fileExists(atPath: marker.path) {
                return current
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path {
                return nil
            }
            current = parent
        }
    }

    public func start() throws {
        if let process, process.isRunning {
            return
        }
        try ensureDirectories()
        let services = repoRoot.appendingPathComponent("services/semantic")
        guard FileManager.default.fileExists(
            atPath: services.appendingPathComponent("pyproject.toml").path
        ) else {
            throw SemanticSidecarError.servicesMissing(services)
        }
        let task = Process()
        let localUV = repoRoot.appendingPathComponent("tools/bin/uv")
        let arguments = [
            "run", "--project", services.path,
            "python", "-m", "semantic",
            "--socket", socketPath.path,
            "--cache", cacheDirectory.path
        ]
        if FileManager.default.isExecutableFile(atPath: localUV.path) {
            task.executableURL = localUV
            task.arguments = arguments
        } else {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            task.arguments = ["uv"] + arguments
        }
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONPATH"] = services
            .appendingPathComponent("src").path
        environment["REPO_ROOT"] = repoRoot.path
        environment["HF_HOME"] = environment["HF_HOME"]
            ?? repoRoot.appendingPathComponent("tools/.cache/huggingface").path
        environment["HF_HUB_CACHE"] = environment["HF_HUB_CACHE"]
            ?? repoRoot
                .appendingPathComponent("tools/.cache/huggingface/hub").path
        environment["HF_ENDPOINT"] = environment["HF_ENDPOINT"]
            ?? "https://hf-mirror.com"
        applyCacheDefaults(&environment)
        task.environment = environment
        task.currentDirectoryURL = services
        let log = try makeLogHandle()
        task.standardOutput = log
        task.standardError = log
        do {
            try task.run()
        } catch {
            throw SemanticSidecarError.launchFailed(error.localizedDescription)
        }
        process = task
        try waitUntilReady()
    }

    public func client() throws -> SemanticClient {
        try SemanticClient(socketPath: socketPath)
    }

    public func stop() {
        // The server is single-threaded, so a graceful shutdown request can
        // wait forever behind an open client connection. Terminate instead;
        // every cache write has already completed by the time we stop.
        if let process, process.isRunning {
            process.terminate()
            let deadline = Date().addingTimeInterval(1)
            while process.isRunning, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.02)
            }
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
            process.waitUntilExit()
        }
        process = nil
        try? FileManager.default.removeItem(at: socketPath)
    }

    deinit {
        if let process, process.isRunning {
            process.terminate()
        }
    }

    // MARK: - Setup

    private func waitUntilReady() throws {
        let deadline = Date().addingTimeInterval(120)
        var lastError = "socket not created"
        while Date() < deadline {
            if !FileManager.default.fileExists(
                atPath: socketPath.path
            ) {
                lastError = "socket not created"
            } else if let client = try? SemanticClient(socketPath: socketPath) {
                do {
                    try client.ping()
                    return
                } catch {
                    lastError = error.localizedDescription
                }
            } else {
                lastError = "socket is not connectable"
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw SemanticSidecarError.notReady(lastError)
    }

    private func applyCacheDefaults(_ environment: inout [String: String]) {
        // Finder-launched apps get launchd's minimal PATH. Include the usual
        // package-manager locations so a non-repo-local uv can still be found.
        let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PATH"] = path + ":/opt/homebrew/bin:/usr/local/bin"
        let cache = repoRoot.appendingPathComponent("tools/.cache")
        let toolchain = repoRoot.appendingPathComponent("tools/.toolchain")
        let defaults = [
            "UV_CACHE_DIR": cache.appendingPathComponent("uv").path,
            "UV_PYTHON_INSTALL_DIR": toolchain.appendingPathComponent("python").path,
            "UV_PYTHON_BIN_DIR": repoRoot.appendingPathComponent("tools/bin").path,
            "PYTHONPYCACHEPREFIX": cache.appendingPathComponent("pycache").path,
            "PIP_CACHE_DIR": cache.appendingPathComponent("pip").path
        ]
        for (key, value) in defaults where environment[key] == nil {
            environment[key] = value
        }
    }

    private func ensureDirectories() throws {
        let directories = [
            socketPath.deletingLastPathComponent(),
            cacheDirectory,
            logURL.deletingLastPathComponent()
        ]
        for directory in directories {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
    }

    private func makeLogHandle() throws -> FileHandle {
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(
                atPath: logURL.path,
                contents: nil
            )
        }
        let handle = try FileHandle(forWritingTo: logURL)
        handle.seekToEndOfFile()
        return handle
    }
}
