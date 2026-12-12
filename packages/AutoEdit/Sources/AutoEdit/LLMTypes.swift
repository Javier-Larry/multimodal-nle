import Foundation
import TimelineCore

public enum LLMProviderKind: String, CaseIterable, Codable, Hashable, Sendable {
    case local
    case openai
    case anthropic
    case deepseek
    case gemini
    case custom

    public var displayName: String {
        switch self {
        case .local: "本地（无需 key）"
        case .openai: "OpenAI"
        case .anthropic: "Anthropic"
        case .deepseek: "DeepSeek"
        case .gemini: "Google Gemini"
        case .custom: "自定义兼容端点"
        }
    }

    public var defaultModel: String {
        switch self {
        case .local: ""
        case .openai: "gpt-4.1"
        case .anthropic: "claude-sonnet-4-5"
        case .deepseek: "deepseek-chat"
        case .gemini: "gemini-2.5-flash"
        case .custom: ""
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openai: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .deepseek: "https://api.deepseek.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        case .local, .custom: ""
        }
    }

    public var needsKey: Bool {
        self != .local
    }

    public var cloudKind: String? {
        self == .local ? nil : rawValue
    }
}

public struct LLMProviderSettings: Codable, Hashable, Sendable {
    public var kind: LLMProviderKind
    public var model: String
    public var baseURL: String
    public var includeImages: Bool

    public init(
        kind: LLMProviderKind = .local,
        model: String = "",
        baseURL: String = "",
        includeImages: Bool = true
    ) {
        self.kind = kind
        self.model = model
        self.baseURL = baseURL
        self.includeImages = includeImages
    }
}

public struct LLMMediaInput: Codable, Hashable, Sendable {
    public let assetID: String
    public let path: String
    public let durationSeconds: Double
    public let label: String?
    public let transcript: String?
    public let sceneTimes: [Double]

    public init(
        assetID: String,
        path: String,
        durationSeconds: Double,
        label: String? = nil,
        transcript: String? = nil,
        sceneTimes: [Double] = []
    ) {
        self.assetID = assetID
        self.path = path
        self.durationSeconds = durationSeconds
        self.label = label
        self.transcript = transcript
        self.sceneTimes = sceneTimes
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case path
        case durationSeconds = "duration_seconds"
        case label
        case transcript
        case sceneTimes = "scene_times"
    }
}

public struct LLMPlanShot: Codable, Hashable, Sendable {
    public let assetID: String
    public let sourceInSeconds: Double
    public let durationSeconds: Double

    public init(
        assetID: String,
        sourceInSeconds: Double,
        durationSeconds: Double
    ) {
        self.assetID = assetID
        self.sourceInSeconds = sourceInSeconds
        self.durationSeconds = durationSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case sourceInSeconds = "source_in_seconds"
        case durationSeconds = "duration_seconds"
    }
}

public struct LLMPlanPayload: Codable, Hashable, Sendable {
    public let title: String
    public let shots: [LLMPlanShot]
    public let musicAssetID: String?

    public init(
        title: String,
        shots: [LLMPlanShot],
        musicAssetID: String?
    ) {
        self.title = title
        self.shots = shots
        self.musicAssetID = musicAssetID
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case shots
        case musicAssetID = "music_asset_id"
    }
}

public struct LLMPlanResult: Codable, Hashable, Sendable {
    public let plan: LLMPlanPayload
    public let provider: String
    public let model: String
    public let storyboardFrames: Int

    public init(
        plan: LLMPlanPayload,
        provider: String,
        model: String,
        storyboardFrames: Int
    ) {
        self.plan = plan
        self.provider = provider
        self.model = model
        self.storyboardFrames = storyboardFrames
    }

    private enum CodingKeys: String, CodingKey {
        case plan
        case provider
        case model
        case storyboardFrames = "storyboard_frames"
    }
}
