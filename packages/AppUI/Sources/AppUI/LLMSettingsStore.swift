import AutoEdit
import Foundation

/// App-side connection state for the preview's single model provider.
///
/// Other `LLMProviderKind` adapters stay in AutoEdit for CLI experiments, but
/// the app never offers or restores them. Connecting is one explicit action:
/// a key that has passed a live request replaces the old key and is the
/// user's consent to send requests to DeepSeek. Disconnecting removes both.
@MainActor
final class LLMSettingsStore: ObservableObject {
    let kind: LLMProviderKind = .deepseek
    var model: String { kind.defaultModel }
    var baseURL: String { kind.defaultBaseURL }

    @Published var includeImages: Bool {
        didSet { persist() }
    }
    /// True only after a successful verification and while a key is stored.
    @Published private(set) var cloudEnabled = false
    @Published private(set) var hasKey = false
    @Published private(set) var isVerifying = false
    @Published private(set) var verificationError: String?

    private let defaults: UserDefaults
    private let secrets: LLMSecretStore

    init(
        defaults: UserDefaults = .standard,
        secrets: LLMSecretStore = KeychainSecretStore()
    ) {
        self.defaults = defaults
        self.secrets = secrets
        let storedKind = defaults.string(forKey: Keys.kind)
        if let storedKind, storedKind != LLMProviderKind.deepseek.rawValue {
            // Preview builds used to persist local or third-party providers.
            // Those adapters are not supported here, so drop their leftovers.
            defaults.removeObject(forKey: Keys.model)
            defaults.removeObject(forKey: Keys.baseURL)
            defaults.removeObject(forKey: Keys.cloudEnabled)
            defaults.set(LLMProviderKind.deepseek.rawValue, forKey: Keys.kind)
        }
        includeImages = defaults.object(forKey: Keys.includeImages) as? Bool ?? true
        let storedKey = secrets.read(account: LLMProviderKind.deepseek.rawValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        hasKey = !storedKey.isEmpty
        cloudEnabled = hasKey
            && (defaults.object(forKey: Keys.cloudEnabled) as? Bool ?? false)
        refreshKeyState()
    }

    var apiKey: String? {
        secrets.read(account: LLMProviderKind.deepseek.rawValue)
    }

    /// Web search uses the same DeepSeek key as the text model.
    var deepSeekAPIKey: String? { apiKey }

    /// The preview always calls a remote endpoint; there is no offline lane.
    var usesCloud: Bool { true }
    var needsCloudConsent: Bool { true }
    var cloudAllowed: Bool { isReady }
    var isReady: Bool { hasKey && cloudEnabled && !isVerifying }

    var statusText: String {
        if isVerifying {
            return "正在验证…"
        }
        if verificationError != nil {
            return "验证失败"
        }
        if !hasKey {
            return "未连接"
        }
        return cloudEnabled ? "已连接 DeepSeek" : "未连接"
    }

    func beginVerification() {
        guard !isVerifying else { return }
        isVerifying = true
        verificationError = nil
    }

    /// A failed attempt never overwrites a key that already works.
    func failVerification(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        verificationError = trimmed.isEmpty ? "验证失败，请稍后再试。" : trimmed
        isVerifying = false
    }

    /// Only call this after the candidate key has passed a live request.
    @discardableResult
    func acceptVerifiedKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            failVerification("请先粘贴 DeepSeek API key。")
            return false
        }
        let saved = secrets.write(trimmed, account: LLMProviderKind.deepseek.rawValue)
        refreshKeyState()
        guard saved, hasKey else {
            failVerification("无法把 key 写入 Keychain。")
            return false
        }
        cloudEnabled = true
        verificationError = nil
        isVerifying = false
        persist()
        return true
    }

    func clearKey() {
        secrets.delete(account: LLMProviderKind.deepseek.rawValue)
        hasKey = false
        cloudEnabled = false
        verificationError = nil
        isVerifying = false
        persist()
    }

    private func refreshKeyState() {
        let stored = secrets.read(account: LLMProviderKind.deepseek.rawValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        hasKey = !stored.isEmpty
    }

    private func persist() {
        defaults.set(LLMProviderKind.deepseek.rawValue, forKey: Keys.kind)
        defaults.set(includeImages, forKey: Keys.includeImages)
        defaults.set(cloudEnabled, forKey: Keys.cloudEnabled)
    }

    private enum Keys {
        static let kind = "llm.provider.kind"
        static let model = "llm.provider.model"
        static let baseURL = "llm.provider.baseURL"
        static let includeImages = "llm.provider.includeImages"
        static let cloudEnabled = "llm.provider.cloudEnabled"
    }
}
