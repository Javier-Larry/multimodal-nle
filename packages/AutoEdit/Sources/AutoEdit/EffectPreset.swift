import Foundation
import TimelineCore

/// Coarse grouping for the preset browser and MCP tool filters.
public enum EffectPresetCategory: String, CaseIterable, Codable, Hashable, Sendable {
    case cinematic
    case retro
    case neon
    case monochrome
    case soft
    case stylized

    public var displayName: String {
        switch self {
        case .cinematic:
            return "电影感"
        case .retro:
            return "复古"
        case .neon:
            return "霓虹"
        case .monochrome:
            return "黑白"
        case .soft:
            return "柔光"
        case .stylized:
            return "风格化"
        }
    }
}

/// A named chain of bounded `ClipEffect`s that can be previewed and applied
/// to a clip as one unit. `effects` respects the timeline limit of 16.
public struct EffectPreset: Codable, Hashable, Sendable, Identifiable {
    public static let maxEffects = 16

    public let id: String
    public let name: String
    public let category: EffectPresetCategory
    public let effects: [ClipEffect]

    public init(
        id: String,
        name: String,
        category: EffectPresetCategory,
        effects: [ClipEffect]
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = category
        self.effects = Array(effects.prefix(Self.maxEffects))
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case category
        case effects
    }

    /// Decoding routes through `init` so externally supplied JSON also obeys
    /// the 16-effect cap instead of bypassing it via synthesized decoding.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            category: try container.decode(EffectPresetCategory.self, forKey: .category),
            effects: try container.decode([ClipEffect].self, forKey: .effects)
        )
    }
}

/// Partial parameter override for one effect kind, or for every effect when
/// `kind` is nil. Nil fields keep the preset's original parameter.
public struct EffectPresetOverride: Codable, Hashable, Sendable {
    public let kind: ClipEffect.Kind?
    public let amount: Double?
    public let intensity: Double?
    public let angle: Double?
    public let seed: Int?

    public init(
        kind: ClipEffect.Kind? = nil,
        amount: Double? = nil,
        intensity: Double? = nil,
        angle: Double? = nil,
        seed: Int? = nil
    ) {
        self.kind = kind
        self.amount = amount
        self.intensity = intensity
        self.angle = angle
        self.seed = seed
    }
}
