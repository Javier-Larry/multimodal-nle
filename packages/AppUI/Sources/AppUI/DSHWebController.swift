// swiftlint:disable file_length
import AppKit
import AutoEdit
import Combine
import Foundation
import SwiftUI
import WebKit

/// Owns the local DeepSeek Harness `web` child process and the `WKWebView`
/// that renders it. The controller lives on `TimelineDemoView`, so switching
/// editor pages hides the web view without stopping the agent or its session.
@MainActor
// swiftlint:disable:next type_body_length
final class DSHWebController: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var statusMessage = ""
    let webView: WKWebView

    private let bridgeServer = AgentToolBridgeServer()
    private var process: Process?
    private var outputPipe: Pipe?
    private var errorPipe: Pipe?
    private var outputBuffer = ""
    private var errorBuffer = ""
    private var timeoutTask: Task<Void, Never>?
    private var terminateObserver: NSObjectProtocol?
    private weak var model: TimelineDemoModel?
    private var apiKey = ""
    private var isStopping = false
    private var hasStarted = false
    private let supportDirectoryOverride: URL?

    /// The embedded Harness keeps its chat, approvals and session list, but its
    /// coding-IDE surfaces (workspace picker, plugin manager, file/shell docks)
    /// are not part of a video editor. Some of those plugins also provide
    /// services the chat depends on, so hide the visible workspace chrome
    /// instead of disabling the plugin, and dismiss the product onboarding.
    static let editorSurfaceScript = """
        (() => {
          const style = document.createElement('style');
          style.id = 'nle-editor-surface';
          style.textContent = `
            [data-sidebar-workspace-header],
            [data-row-key^="workspace:"],
            [aria-label="选择工作区"],
            [aria-label="Choose workspace"],
            [aria-label^="访问模式"],
            [aria-label^="Access mode"],
            [aria-label^="选择模型"],
            [aria-label^="Select model"] { display: none !important; }
            /* A fresh Harness home has no stored theme, so its caption token
               can match the composer background. Keep the hint legible. */
            [data-composer-placeholder] { color: #9aa1ac !important; }
            [data-composer-input]:empty + [data-composer-placeholder] {
              visibility: visible !important;
            }
          `;
          (document.head || document.documentElement).appendChild(style);
          const hide = (element) => {
            if (!(element instanceof HTMLElement)) return;
            element.style.setProperty('display', 'none', 'important');
          };
          const sweep = () => {
            // The Harness is a generic coding chat. In this editor its
            // workspace, task-preset and model pickers describe a coding
            // sandbox that the user never chooses here, so keep the chat
            // itself and remove those controls as they re-render.
            document.querySelectorAll(
              '[aria-label="选择工作区"], [aria-label="Choose workspace"],'
              + '[aria-label^="访问模式"], [aria-label^="Access mode"],'
              + '[aria-label^="选择模型"], [aria-label^="Select model"]'
            ).forEach(hide);
            for (const label of ['标准模式', '探索未至之境', '预览版']) {
              const leaf = [...document.querySelectorAll('button, span, div, h1, h2, p')]
                .find((candidate) => candidate.children.length === 0
                  && candidate.textContent.trim() === label);
              if (leaf) {
                const button = leaf.closest('button, [role="button"]');
                hide(button || leaf);
              }
            }
            const next = [...document.querySelectorAll('button')]
              .find((candidate) => candidate.textContent.trim() === '继续');
            if (next && next.offsetParent !== null) next.click();
          };
          const timer = setInterval(sweep, 400);
          setTimeout(() => clearInterval(timer), 15000);
        })();
        """

    init(supportDirectory: URL? = nil) {
        self.supportDirectoryOverride = supportDirectory
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: Self.editorSurfaceScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.underPageBackgroundColor = NSColor(calibratedWhite: 0.04, alpha: 1)
        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.shutdown()
            }
        }
    }

    func ensureStarted(apiKey: String, model: TimelineDemoModel) {
        self.model = model
        self.apiKey = apiKey
        guard !hasStarted else { return }
        hasStarted = true
        launch(apiKey: apiKey)
    }

    func restart(apiKey: String, model: TimelineDemoModel) {
        self.model = model
        self.apiKey = apiKey
        shutdown()
        hasStarted = true
        launch(apiKey: apiKey)
    }

    func shutdown() {
        isStopping = true
        timeoutTask?.cancel()
        timeoutTask = nil
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        outputPipe = nil
        errorPipe = nil
        if let process, process.isRunning {
            process.terminate()
        }
        process = nil
        bridgeServer.stop()
        hasStarted = false
        state = .idle
        statusMessage = ""
    }

    // swiftlint:disable:next function_body_length
    private func launch(apiKey: String) {
        isStopping = false
        outputBuffer = ""
        errorBuffer = ""
        state = .starting
        statusMessage = "正在启动 DeepSeek Harness…"
        do {
            let runtime = try DSHWebRuntime.locate()
            let support: URL
            if let supportDirectoryOverride {
                try FileManager.default.createDirectory(
                    at: supportDirectoryOverride,
                    withIntermediateDirectories: true
                )
                support = supportDirectoryOverride
            } else if let argumentDirectory = Self.commandLineSupportDirectory() {
                // LaunchServices does not reliably forward `open --env` on
                // every macOS build; a command-line flag keeps isolated
                // screenshot/test runs on a clean Harness home.
                try FileManager.default.createDirectory(
                    at: argumentDirectory,
                    withIntermediateDirectories: true
                )
                support = argumentDirectory
            } else if let override = ProcessInfo.processInfo.environment["NLE_DSH_HOME"],
                      !override.isEmpty {
                // Lets screenshots and smoke tests run against a clean
                // Harness home without touching the user's session list.
                let directory = URL(fileURLWithPath: override, isDirectory: true)
                try FileManager.default.createDirectory(
                    at: directory,
                    withIntermediateDirectories: true
                )
                support = directory
            } else {
                support = try DSHWebRuntime.supportDirectory()
            }
            let patchURL = support.appendingPathComponent("nle-mcp.patch.yml")
            let socketPath = DSHWebRuntime.bridgeSocketPath()
            SkillLibrary.seedBuiltins(
                root: support.appendingPathComponent("skills", isDirectory: true)
            )
            try DSHWebRuntime.seedDefaultWorkspaceIfNeeded(support: support)
            try DSHWebRuntime.writePatch(
                to: patchURL,
                helperPath: runtime.mcpHelper.path,
                socketPath: socketPath
            )
            do {
                try bridgeServer.start(path: socketPath) { [weak self] data in
                    guard let self else {
                        return Data("{\"ok\":false,\"error\":\"app is closing\"}".utf8)
                    }
                    return await self.answerBridge(data)
                }
            } catch {
                // A stale socket left by a crashed previous launch is possible;
                // the server already unlinks before binding, so surface the
                // concrete error instead of retrying blindly.
                throw error
            }
            let process = Process()
            process.executableURL = runtime.node
            process.arguments = [
                runtime.binJS.path,
                "web",
                "--patch", patchURL.path,
                "--host", "127.0.0.1",
                "--no-open",
                "--port", "0"
            ]
            process.currentDirectoryURL = support
            var environment = ProcessInfo.processInfo.environment
            environment["DSH_HOME"] = support.path
            environment["NLE_TOOL_SOCKET"] = socketPath
            if !apiKey.isEmpty {
                environment["DEEPSEEK_API_KEY"] = apiKey
            }
            process.environment = environment
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                let text = String(data: data, encoding: .utf8) ?? ""
                Task { @MainActor [weak self] in
                    self?.consumeOutput(text)
                }
            }
            errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                let text = String(data: data, encoding: .utf8) ?? ""
                Task { @MainActor [weak self] in
                    self?.consumeError(text)
                }
            }
            process.terminationHandler = { [weak self] finished in
                Task { @MainActor [weak self] in
                    self?.processExited(status: finished.terminationStatus)
                }
            }
            try process.run()
            self.process = process
            self.outputPipe = outPipe
            self.errorPipe = errPipe
            timeoutTask?.cancel()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                guard !Task.isCancelled, let self, self.state == .starting else { return }
                self.fail("启动超时：DeepSeek Harness 没有在 45 秒内就绪。\n\(self.errorBuffer.suffix(600))")
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private static func commandLineSupportDirectory() -> URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--nle-dsh-home"),
              arguments.indices.contains(flag + 1) else {
            return nil
        }
        let path = arguments[flag + 1]
        guard !path.isEmpty, path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func answerBridge(_ data: Data) async -> Data {
        guard let model else {
            return Data("{\"ok\":false,\"error\":\"NLE 应用尚未就绪\"}".utf8)
        }
        return await model.handleToolBridge(data, apiKey: apiKey)
    }

    private func consumeOutput(_ text: String) {
        outputBuffer += text
        if outputBuffer.count > 64_000 {
            outputBuffer = String(outputBuffer.suffix(32_000))
        }
        guard state == .starting else { return }
        let clean = outputBuffer.replacingOccurrences(
            of: "\u{001B}\\[[0-9;]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
        guard let url = DSHWebRuntime.firstWebURL(in: clean) else { return }
        state = .ready
        statusMessage = "DeepSeek Harness 已连接 \(url.port ?? 0)"
        timeoutTask?.cancel()
        timeoutTask = nil
        webView.load(URLRequest(url: url))
    }

    private func consumeError(_ text: String) {
        errorBuffer += text
        if errorBuffer.count > 32_000 {
            errorBuffer = String(errorBuffer.suffix(16_000))
        }
    }

    private func processExited(status: Int32) {
        guard !isStopping else { return }
        bridgeServer.stop()
        fail("DeepSeek Harness 已退出（状态 \(status)）。\n\(errorBuffer.suffix(800))")
    }

    private func fail(_ message: String) {
        timeoutTask?.cancel()
        timeoutTask = nil
        state = .failed(message)
        statusMessage = message
    }
}

extension DSHWebController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        guard state == .ready else { return }
        fail("无法打开 DeepSeek Harness 页面：\(error.localizedDescription)")
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        guard state == .ready else { return }
        fail("无法连接 DeepSeek Harness 页面：\(error.localizedDescription)")
    }
}

extension DSHWebController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
        }
        return nil
    }
}

struct DSHWebPanel: NSViewRepresentable {
    @ObservedObject var web: DSHWebController

    func makeNSView(context: Context) -> WKWebView {
        web.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct DSHWebRuntime {
    let node: URL
    let binJS: URL
    let mcpHelper: URL

    static func supportDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base
            .appendingPathComponent("MultimodalNLE", isDirectory: true)
            .appendingPathComponent("DSH", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    static func bridgeSocketPath() -> String {
        "/tmp/multimodal-nle-tools-\(getuid()).sock"
    }

    /// A fresh Harness home opens with an inert composer until a workspace is
    /// registered. The workspace chrome is hidden in this editor, so create a
    /// private default workspace before first launch; otherwise a new user
    /// could never type. Never touch an existing workspace registry.
    static func seedDefaultWorkspaceIfNeeded(support: URL) throws {
        let fileManager = FileManager.default
        let storages = support.appendingPathComponent("storages", isDirectory: true)
        let registry = storages.appendingPathComponent("workspace.json")
        guard !fileManager.fileExists(atPath: registry.path) else { return }
        let workspaceDirectory = support.appendingPathComponent("Workspace", isDirectory: true)
        try fileManager.createDirectory(at: workspaceDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: storages, withIntermediateDirectories: true)
        let workspaceID = UUID().uuidString.lowercased()
        let environmentID = UUID().uuidString.lowercased()
        let now = ISO8601DateFormatter().string(from: Date())
        let record: [String: Any] = [
            "unit": ["name": "workspace", "version": 3],
            "global": [
                "initialized": true,
                "workspaceIds": [workspaceID],
                "archivedSessionIds": [String](),
                "pinnedSessionIds": [String](),
                "defaultWorkspaceId": workspaceID
            ],
            "tables": [
                "workspaces": [
                    workspaceID: [
                        "title": "Nucleus Workspace",
                        "defaultEnvironmentId": environmentID,
                        "sessionIds": [String](),
                        "createdAt": now,
                        "updatedAt": now
                    ]
                ],
                "environments": [
                    environmentID: [
                        "resources": [["kind": "dir", "path": workspaceDirectory.path]],
                        "createdAt": now,
                        "updatedAt": now
                    ]
                ]
            ]
        ]
        let data = try JSONSerialization.data(
            withJSONObject: record,
            options: [.prettyPrinted, .sortedKeys]
        )
        try data.write(to: registry, options: .atomic)
    }

    static func locate() throws -> DSHWebRuntime {
        let fileManager = FileManager.default
        let override = ProcessInfo.processInfo.environment["NLE_DSH_RUNTIME_ROOT"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let resources = override ?? Bundle.main.resourceURL {
            let root = resources.appendingPathComponent("DSH", isDirectory: true)
            let node = root.appendingPathComponent("node")
            let binJS = root.appendingPathComponent("node_modules/@deepseek-ai/dsh/lib/bin.js")
            let helper = resources.appendingPathComponent("nle-mcp")
            if fileManager.isExecutableFile(atPath: node.path),
               fileManager.fileExists(atPath: binJS.path),
               fileManager.isExecutableFile(atPath: helper.path) {
                return DSHWebRuntime(node: node, binJS: binJS, mcpHelper: helper)
            }
        }
        if let repo = SemanticSidecar.locateRepoRoot() {
            let probe = repo.appendingPathComponent("tools/.cache/dsh-npm-probe")
            let binJS = probe.appendingPathComponent("node_modules/@deepseek-ai/dsh/lib/bin.js")
            let helper = repo.appendingPathComponent("tools/.cache/agent-bridge/nle-mcp")
            if fileManager.fileExists(atPath: binJS.path),
               fileManager.isExecutableFile(atPath: helper.path),
               let node = findNode() {
                return DSHWebRuntime(node: node, binJS: binJS, mcpHelper: helper)
            }
        }
        throw DSHWebError.runtimeMissing
    }

    private static func findNode() -> URL? {
        let fileManager = FileManager.default
        var candidates: [String] = []
        if let explicit = ProcessInfo.processInfo.environment["NLE_NODE_PATH"], !explicit.isEmpty {
            candidates.append(explicit)
        }
        candidates.append(
            "\(NSHomeDirectory())/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/node/bin/node"
        )
        candidates.append(contentsOf: [
            "/opt/homebrew/bin/node",
            "/usr/local/bin/node"
        ])
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                candidates.append(String(directory) + "/node")
            }
        }
        return candidates.first { fileManager.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    static func writePatch(to url: URL, helperPath: String, socketPath: String) throws {
        let command = yamlQuoted(helperPath)
        let socket = yamlQuoted(socketPath)
        let yaml = """
        - insert:
            - id: mcp-nle
              name: '@deepseek-ai/dsh-mcp-client'
              config:
                serverName: nle
                transport: stdio
                command: \(command)
                args: ["--socket", \(socket)]
                toolCallTimeoutMs: 120000
                startupTimeoutMs: 20000
                failOnStartupError: false

        # The AI page is an editing workspace, not a coding IDE: remove the
        # workspace picker, plugin manager, shell/files browser and side panels
        # that only make sense for a software project.
        """
        let hiddenSurfaces = [
            "ui-plugin-manager",
            "ui-sidebar-files",
            "ui-sidebar-terminal",
            "ui-sidebar-browser",
            "ui-sidebar-documentpreview",
            "ui-code-viewer",
            "ui-jobs",
            "ui-schedule",
            "ui-goal",
            "client-ui-plugin-recommendations",
            "ui-agent-team",
            "ui-trajectory"
        ]
        let hiddenRows = hiddenSurfaces.map { id in
            "- id: \(id)\n  disabled: true"
        }.joined(separator: "\n")
        let fullYAML = yaml + "\n" + hiddenRows + "\n"
        try fullYAML.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func yamlQuoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func firstWebURL(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(
            pattern: #"http://127\.0\.0\.1:[0-9]+/\?token=[^\s]+"#
        ) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let matchRange = Range(match.range, in: text) else {
            return nil
        }
        return URL(string: String(text[matchRange]))
    }
}

enum DSHWebError: LocalizedError {
    case runtimeMissing

    var errorDescription: String? {
        switch self {
        case .runtimeMissing:
            "找不到内置的 DeepSeek Harness 运行时。请重新运行 tools/package-app.sh 构建完整 App。"
        }
    }
}
