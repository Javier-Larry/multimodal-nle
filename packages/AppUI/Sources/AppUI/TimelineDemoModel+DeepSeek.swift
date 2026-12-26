import AutoEdit
import Foundation

extension TimelineDemoModel {
    /// Verifies a DeepSeek key with a one-token request through the agent
    /// sidecar. Returns nil on success, or a user-facing explanation.
    func verifyDeepSeekKey(_ rawKey: String) async -> String? {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return "请先粘贴 DeepSeek API key。"
        }
        guard let repoRoot = SemanticSidecar.locateRepoRoot() else {
            return "找不到 agent sidecar。这个预览版需要从源码仓库运行。"
        }
        let provider = LLMProviderSettings(
            kind: .deepseek,
            model: LLMProviderKind.deepseek.defaultModel,
            baseURL: LLMProviderKind.deepseek.defaultBaseURL,
            includeImages: false
        )
        return await Task.detached(priority: .userInitiated) {
            let sidecar = AgentSidecar(repoRoot: repoRoot)
            do {
                try sidecar.start()
                defer { sidecar.stop() }
                let client = try sidecar.client()
                try client.check(provider: provider, apiKey: key)
                return nil
            } catch let error as AgentClientError {
                return Self.connectionMessage(for: error)
            } catch {
                return "无法验证 DeepSeek：\(error.localizedDescription)"
            }
        }.value
    }

    private nonisolated static func connectionMessage(
        for error: AgentClientError
    ) -> String {
        switch error {
        case let .server(code, message):
            if code == "network_error" {
                return "无法连接 DeepSeek：网络不可用或请求超时。"
            }
            return message
        case .unavailable, .transport:
            return "无法启动或连接 agent sidecar。请确认已按 README 安装 Python 依赖。"
        case .decoding:
            return "DeepSeek 返回了无法识别的响应。"
        }
    }
}
