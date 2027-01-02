import Foundation

/// How the audio embedded in a clip's asset is treated.
///
/// Video files usually carry their own audio. Before M4 the timeline only
/// played audio clips, so importing a video silently dropped its sound. The
/// default is therefore `embedded`: a clip keeps the sound it was shot with
/// unless an edit explicitly mutes it.
public enum ClipAudioMode: String, Hashable, Sendable, Codable {
    case embedded
    case muted
}

/// A placed piece of an asset.
///
/// Source and destination durations stay in a fixed ratio: the clip plays
/// `sourceRange` at `speed`. At normal speed the two durations are equal.
public struct Clip: Hashable, Sendable, Codable { // swiftlint:disable:this type_body_length
    public let id: ClipID
    public let assetID: AssetID
    public let sourceKind: ClipSourceKind
    public let text: ClipText?
    /// Set only for `.sequence` source clips; the placement window lives in
    /// `sourceRange`, so trimming a nested clip never edits the child sequence.
    public let nestedSequenceID: SequenceID?
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let audioMode: ClipAudioMode
    public let speed: ClipSpeed
    public let transform: ClipTransform
    public let blendMode: ClipBlendMode
    public let transitionOut: Transition?
    public let animation: ClipAnimation?
    public let audio: ClipAudioSettings
    public let color: ClipColorGrade
    public let lut: ClipLUT?
    public let chromaKey: ClipChromaKey?
    public let secondaryGrade: ClipSecondaryGrade?
    public let masks: [ClipMask]
    public let effects: [ClipEffect]
    /// Ties clips that an agent link/sync edit should move together. Group
    /// membership is advisory rather than exclusive: splitting a linked clip
    /// yields two clips that both keep the group.
    public var linkGroupID: UUID?

    // swiftlint:disable:next function_body_length
    public init(
        id: ClipID = ClipID(),
        assetID: AssetID,
        sourceKind: ClipSourceKind = .video,
        text: ClipText? = nil,
        nestedSequenceID: SequenceID? = nil,
        sourceRange: TimeRange,
        destRange: TimeRange,
        audioMode: ClipAudioMode = .embedded,
        speed: ClipSpeed = .normal,
        transform: ClipTransform = .identity,
        blendMode: ClipBlendMode = .normal,
        transitionOut: Transition? = nil,
        animation: ClipAnimation? = nil,
        audio: ClipAudioSettings = .unity,
        color: ClipColorGrade = .identity,
        lut: ClipLUT? = nil,
        chromaKey: ClipChromaKey? = nil,
        secondaryGrade: ClipSecondaryGrade? = nil,
        masks: [ClipMask] = [],
        effects: [ClipEffect] = [],
        linkGroupID: UUID? = nil
    ) throws(TimelineModelError) {
        // Explicit validation keeps every model error typed and local.
        try Self.validateTiming(
            sourceRange: sourceRange,
            destRange: destRange,
            speed: speed
        )
        try Self.validateSourceFields(
            sourceKind: sourceKind,
            text: text,
            nestedSequenceID: nestedSequenceID,
            nested: NestedFields(
                speed: speed,
                transform: transform,
                blendMode: blendMode,
                transitionOut: transitionOut,
                animation: animation,
                audio: audio,
                color: color,
                lut: lut,
                chromaKey: chromaKey,
                secondaryGrade: secondaryGrade,
                masks: masks,
                effects: effects
            )
        )
        try Self.validateEffects(
            transform: transform,
            animation: animation,
            audio: audio,
            masks: masks,
            effects: effects,
            duration: destRange.duration
        )

        self.id = id
        self.assetID = assetID
        self.sourceKind = sourceKind
        self.text = text
        self.nestedSequenceID = nestedSequenceID
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.audioMode = audioMode
        self.speed = speed
        self.transform = transform
        self.blendMode = blendMode
        self.transitionOut = transitionOut
        self.animation = animation
        self.audio = audio
        self.color = color
        self.lut = lut
        self.chromaKey = chromaKey
        self.secondaryGrade = secondaryGrade
        self.masks = masks
        self.effects = effects
        self.linkGroupID = linkGroupID
    }

    /// Evaluates the keyframed transform at a clip-local destination time.
    public func transform(atLocalTime time: RationalTime) -> ClipTransform {
        guard let animation else {
            return transform
        }
        return animation.transform(base: transform, at: time)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case assetID
        case sourceKind
        case text
        case nestedSequenceID
        case sourceRange
        case destRange
        case audioMode
        case speed
        case transform
        case blendMode
        case transitionOut
        case animation
        case audio
        case color
        case lut
        case chromaKey
        case secondaryGrade
        case masks
        case effects
        case linkGroupID
    }

    // swiftlint:disable:next function_body_length
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(ClipID.self, forKey: .id)
        let assetID = try container.decode(AssetID.self, forKey: .assetID)
        let sourceKind = try container.decode(
            ClipSourceKind.self, forKey: .sourceKind, default: .video
        )
        let text = try container.decodeIfPresent(
            ClipText.self,
            forKey: .text
        )
        let nestedSequenceID = try container.decodeIfPresent(
            SequenceID.self,
            forKey: .nestedSequenceID
        )
        let sourceRange = try container.decode(TimeRange.self, forKey: .sourceRange)
        let destRange = try container.decode(TimeRange.self, forKey: .destRange)
        let audioMode = try container.decode(
            ClipAudioMode.self, forKey: .audioMode, default: .embedded
        )
        let speed = try container.decode(
            ClipSpeed.self, forKey: .speed, default: .normal
        )
        let transform = try container.decode(
            ClipTransform.self, forKey: .transform, default: .identity
        )
        let blendMode = try container.decode(
            ClipBlendMode.self, forKey: .blendMode, default: .normal
        )
        let transitionOut = try container.decodeIfPresent(
            Transition.self, forKey: .transitionOut
        )
        let animation = try container.decodeIfPresent(
            ClipAnimation.self, forKey: .animation
        )
        let effects = try Self.decodeEffects(from: container)
        let linkGroupID = try container.decodeIfPresent(
            UUID.self,
            forKey: .linkGroupID
        )

        do {
            try self.init(
                id: id,
                assetID: assetID,
                sourceKind: sourceKind,
                text: text,
                nestedSequenceID: nestedSequenceID,
                sourceRange: sourceRange,
                destRange: destRange,
                audioMode: audioMode,
                speed: speed,
                transform: transform,
                blendMode: blendMode,
                transitionOut: transitionOut,
                animation: animation,
                audio: effects.audio,
                color: effects.color,
                lut: effects.lut,
                chromaKey: effects.chromaKey,
                secondaryGrade: effects.secondaryGrade,
                masks: effects.masks,
                effects: effects.effects,
                linkGroupID: linkGroupID
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .sourceRange,
                in: container,
                debugDescription: "Invalid clip: \(error)"
            )
        }
    }

    private struct Effects {
        let audio: ClipAudioSettings
        let color: ClipColorGrade
        let lut: ClipLUT?
        let chromaKey: ClipChromaKey?
        let secondaryGrade: ClipSecondaryGrade?
        let masks: [ClipMask]
        let effects: [ClipEffect]
    }

    private static func decodeEffects(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> Effects {
        Effects(
            audio: try container.decode(
                ClipAudioSettings.self, forKey: .audio, default: .unity
            ),
            color: try container.decode(
                ClipColorGrade.self, forKey: .color, default: .identity
            ),
            lut: try container.decodeIfPresent(ClipLUT.self, forKey: .lut),
            chromaKey: try container.decodeIfPresent(
                ClipChromaKey.self,
                forKey: .chromaKey
            ),
            secondaryGrade: try container.decodeIfPresent(
                ClipSecondaryGrade.self,
                forKey: .secondaryGrade
            ),
            masks: try container.decode(
                [ClipMask].self, forKey: .masks, default: []
            ),
            effects: try container.decode(
                [ClipEffect].self, forKey: .effects, default: []
            )
        )
    }

    /// Defaults are omitted so v2 projects stay compact and v1-shaped clips
    /// keep decoding without a migration.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(assetID, forKey: .assetID)
        if sourceKind != .video {
            try container.encode(sourceKind, forKey: .sourceKind)
        }
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(
            nestedSequenceID,
            forKey: .nestedSequenceID
        )
        try container.encode(sourceRange, forKey: .sourceRange)
        try container.encode(destRange, forKey: .destRange)
        if audioMode != .embedded {
            try container.encode(audioMode, forKey: .audioMode)
        }
        if !speed.isNormal {
            try container.encode(speed, forKey: .speed)
        }
        if !transform.isIdentity {
            try container.encode(transform, forKey: .transform)
        }
        if blendMode != .normal {
            try container.encode(blendMode, forKey: .blendMode)
        }
        try container.encodeIfPresent(transitionOut, forKey: .transitionOut)
        try container.encodeIfPresent(animation, forKey: .animation)
        if !audio.isUnity {
            try container.encode(audio, forKey: .audio)
        }
        if !color.isIdentity {
            try container.encode(color, forKey: .color)
        }
        try container.encodeIfPresent(lut, forKey: .lut)
        try container.encodeIfPresent(chromaKey, forKey: .chromaKey)
        try container.encodeIfPresent(secondaryGrade, forKey: .secondaryGrade)
        if !masks.isEmpty {
            try container.encode(masks, forKey: .masks)
        }
        if !effects.isEmpty {
            try container.encode(effects, forKey: .effects)
        }
        try container.encodeIfPresent(linkGroupID, forKey: .linkGroupID)
    }
}

private extension KeyedDecodingContainer {
    /// Treats a missing additive field as its documented default so older
    /// documents keep decoding without a migration.
    func decode<T: Decodable>(
        _ type: T.Type,
        forKey key: Key,
        default fallback: T
    ) throws -> T {
        try decodeIfPresent(type, forKey: key) ?? fallback
    }
}
