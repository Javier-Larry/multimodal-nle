import AutoEdit
import Foundation

@MainActor
final class LLMSettingsStore: ObservableObject {
    @Published var kind: LLMProviderKind {
        didSet {
            guard kind != oldValue else { return }
            model = kind.defaultModel
            baseURL = kind.defaultBaseURL
            persist()
            refreshKeyState()
        }
    }
    @Published var model: String {
        didSet { persist() }
    }
    @Published var baseURL: String {
        didSet { persist() }
    }
    @Published var includeImages: Bool {
        didSet { persist() }
    }
    @Published private(set) var hasKey = false

    private let defaults: UserDefaults
    private let secrets: LLMSecretStore

    init(
        defaults: UserDefaults = .standard,
        secrets: LLMSecretStore = KeychainSecretStore()
    ) {
        self.defaults = defaults
        self.secrets = secrets
        let storedKind = defaults.string(forKey: Keys.kind)
            .flatMap(LLMProviderKind.init(rawValue:)) ?? .local
        self.kind = storedKind
        self.model = defaults.string(forKey: Keys.model)
            ?? storedKind.defaultModel
        self.baseURL = defaults.string(forKey: Keys.baseURL)
            ?? storedKind.defaultBaseURL
        self.includeImages = defaults.object(forKey: Keys.includeImages)
            as? Bool ?? true
        refreshKeyState()
    }

    var apiKey: String? {
        secrets.read(account: kind.rawValue)
    }

    var isReady: Bool {
        if !kind.needsKey {
            return true
        }
        return !model.trimmingCharacters(in: .whitespaces).isEmpty && hasKey
    }

    @discardableResult
    func saveKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let saved = secrets.write(trimmed, account: kind.rawValue)
        refreshKeyState()
        return saved
    }

    func clearKey() {
        secrets.delete(account: kind.rawValue)
        refreshKeyState()
    }

    private func refreshKeyState() {
        hasKey = !(secrets.read(account: kind.rawValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private func persist() {
        defaults.set(kind.rawValue, forKey: Keys.kind)
        defaults.set(model, forKey: Keys.model)
        defaults.set(baseURL, forKey: Keys.baseURL)
        defaults.set(includeImages, forKey: Keys.includeImages)
    }

    private enum Keys {
        static let kind = "llm.provider.kind"
        static let model = "llm.provider.model"
        static let baseURL = "llm.provider.baseURL"
        static let includeImages = "llm.provider.includeImages"
    }
}
