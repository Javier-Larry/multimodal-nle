import Foundation
import TimelineCore

public struct SetClipTransformArgs: Codable, Sendable {
    public let clipID: ClipID
    public let transform: TransformPatch

    public init(clipID: ClipID, transform: TransformPatch) {
        self.clipID = clipID
        self.transform = transform
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case transform
    }
}

public struct SetClipBlendModeArgs: Codable, Sendable {
    public let clipID: ClipID
    public let blendMode: ClipBlendMode

    public init(clipID: ClipID, blendMode: ClipBlendMode) {
        self.clipID = clipID
        self.blendMode = blendMode
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case blendMode = "blend_mode"
    }
}

public struct SetClipColorArgs: Codable, Sendable {
    public let clipID: ClipID
    public let color: ColorPatch

    public init(clipID: ClipID, color: ColorPatch) {
        self.clipID = clipID
        self.color = color
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case color
    }
}

public struct SetClipAudioArgs: Codable, Sendable {
    public let clipID: ClipID
    public let audio: AudioPatch

    public init(clipID: ClipID, audio: AudioPatch) {
        self.clipID = clipID
        self.audio = audio
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case audio
    }
}

public struct SetClipSpeedArgs: Codable, Sendable {
    public let clipID: ClipID
    public let speed: ClipSpeed

    public init(clipID: ClipID, speed: ClipSpeed) {
        self.clipID = clipID
        self.speed = speed
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case speed
    }
}

public struct SetClipMasksArgs: Codable, Sendable {
    public let clipID: ClipID
    public let masks: [MaskPatch]

    public init(clipID: ClipID, masks: [MaskPatch]) {
        self.clipID = clipID
        self.masks = masks
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case masks
    }
}

/// Nullable members must be present: `null` clears the value, while omitting the
/// key is an argument error instead of a silent no-op.
public struct SetClipTransitionArgs: Sendable {
    public let clipID: ClipID
    public let transition: TransitionPatch?

    public init(clipID: ClipID, transition: TransitionPatch?) {
        self.clipID = clipID
        self.transition = transition
    }
}

extension SetClipTransitionArgs: Decodable {
    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case transition
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.clipID = try container.decode(ClipID.self, forKey: .clipID)
        self.transition = try decodeRequiredNullable(
            TransitionPatch.self,
            from: container,
            forKey: .transition
        )
    }
}

public struct SetClipAnimationArgs: Sendable {
    public let clipID: ClipID
    public let animation: AnimationPatch?

    public init(clipID: ClipID, animation: AnimationPatch?) {
        self.clipID = clipID
        self.animation = animation
    }
}

extension SetClipAnimationArgs: Decodable {
    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case animation
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.clipID = try container.decode(ClipID.self, forKey: .clipID)
        self.animation = try decodeRequiredNullable(
            AnimationPatch.self,
            from: container,
            forKey: .animation
        )
    }
}

public struct SetClipLUTArgs: Sendable {
    public let clipID: ClipID
    public let lut: LUTPatch?

    public init(clipID: ClipID, lut: LUTPatch?) {
        self.clipID = clipID
        self.lut = lut
    }
}

extension SetClipLUTArgs: Decodable {
    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case lut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.clipID = try container.decode(ClipID.self, forKey: .clipID)
        self.lut = try decodeRequiredNullable(
            LUTPatch.self,
            from: container,
            forKey: .lut
        )
    }
}

public struct SetClipChromaKeyArgs: Sendable {
    public let clipID: ClipID
    public let chromaKey: ChromaKeyPatch?

    public init(clipID: ClipID, chromaKey: ChromaKeyPatch?) {
        self.clipID = clipID
        self.chromaKey = chromaKey
    }
}

extension SetClipChromaKeyArgs: Decodable {
    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case chromaKey = "chroma_key"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.clipID = try container.decode(ClipID.self, forKey: .clipID)
        self.chromaKey = try decodeRequiredNullable(
            ChromaKeyPatch.self,
            from: container,
            forKey: .chromaKey
        )
    }
}

/// Decodes a value that must be present but may be explicitly null.
private func decodeRequiredNullable<Value: Decodable, Key: CodingKey>(
    _ type: Value.Type,
    from container: KeyedDecodingContainer<Key>,
    forKey key: Key
) throws -> Value? {
    guard container.contains(key) else {
        throw DecodingError.keyNotFound(
            key,
            DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "\(key.stringValue) is required; use null to clear"
            )
        )
    }
    return try container.decodeIfPresent(type, forKey: key)
}
