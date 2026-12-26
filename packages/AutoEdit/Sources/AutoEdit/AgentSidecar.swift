import Darwin
import Foundation

/// Launches the Python agent sidecar that talks to the user's chosen provider.
public final class AgentSidecar {
    public let repoRoot: URL
    public let socketPath: URL
    private let logURL: URL
    private var process: Process?

    public init(repoRoot: URL) {
        self.repoRoot = repoRoot
        self.socketPath = repoRoot.appendingPathComponent("tools/.cache/run/agent.sock")
        self.logURL = repoRoot.appendingPathComponent("tools/.cache/logs/agent.log")
    }

    public func start() throws {
        if let process, process.isRunning {
            return
        }
        try ensureDirectories()
        let services = repoRoot.appendingPathComponent("services/agent")
        guard FileManager.default.fileExists(
            atPath: services.appendingPathComponent("pyproject.toml").path
        ) else {
            throw SemanticSidecarError.servicesMissing(services)
        }
        let task = Process()
        let localUV = repoRoot.appendingPathComponent("tools/bin/uv")
        let arguments = [
            "run", "--project", services.path,
            "python", "-m", "agent_service",
            "--socket", socketPath.path
        ]
        if FileManager.default.isExecutableFile(atPath: localUV.path) {
            task.executableURL = localUV
            task.arguments = arguments
        } else {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            task.arguments = ["uv"] + arguments
        }
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONPATH"] = services.appendingPathComponent("src").path
        environment["REPO_ROOT"] = repoRoot.path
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

    public func client() throws -> AgentClient {
        try AgentClient(socketPath: socketPath)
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

    private func waitUntilReady() throws {
        let deadline = Date().addingTimeInterval(60)
        var lastError = "socket not created"
        while Date() < deadline {
            if !FileManager.default.fileExists(atPath: socketPath.path) {
                lastError = "socket not created"
            } else if let client = try? AgentClient(socketPath: socketPath) {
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
        for directory in [
            socketPath.deletingLastPathComponent(),
            logURL.deletingLastPathComponent()
        ] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
    }

    private func makeLogHandle() throws -> FileHandle {
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: logURL)
        handle.seekToEndOfFile()
        return handle
    }
}
