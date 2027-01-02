import Foundation
import TimelineCore

public struct ClipEffectPatch: Codable, Sendable {
    public let id: UUID?
    public let kind: ClipEffect.Kind
    public let amount: Double
    public let intensity: Double?
    public let angle: Double?
    public let seed: Int?

    public init(
        id: UUID? = nil,
        kind: ClipEffect.Kind,
        amount: Double,
        intensity: Double? = nil,
        angle: Double? = nil,
        seed: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.intensity = intensity
        self.angle = angle
        self.seed = seed
    }

    func model() throws -> ClipEffect {
        try ClipEffect(
            id: id ?? UUID(),
            kind: kind,
            amount: amount,
            intensity: intensity ?? 1,
            angle: angle ?? 45,
            seed: seed ?? 1
        )
    }
}

public struct SetClipEffectsArgs: Codable, Sendable {
    public let clipID: ClipID
    public let effects: [ClipEffectPatch]
    public let append: Bool?

    public init(
        clipID: ClipID,
        effects: [ClipEffectPatch],
        append: Bool? = false
    ) {
        self.clipID = clipID
        self.effects = effects
        self.append = append
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case effects
        case append
    }
}
