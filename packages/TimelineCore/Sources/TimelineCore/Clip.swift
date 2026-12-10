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
public struct Clip: Hashable, Sendable, Codable {
    public let id: ClipID
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let audioMode: ClipAudioMode
    public let speed: ClipSpeed
    public let transform: ClipTransform
    public let blendMode: ClipBlendMode
    public let transitionOut: Transition?
    public let animation: ClipAnimation?
    public let audio: ClipAudioSettings

    public init(
        id: ClipID = ClipID(),
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange,
        audioMode: ClipAudioMode = .embedded,
        speed: ClipSpeed = .normal,
        transform: ClipTransform = .identity,
        blendMode: ClipBlendMode = .normal,
        transitionOut: Transition? = nil,
        animation: ClipAnimation? = nil,
        audio: ClipAudioSettings = .unity
    ) throws(TimelineModelError) {
        guard sourceRange.duration > .zero else {
            throw .emptySourceRange
        }
        let expectedDuration = try speed.destinationDuration(forSource: sourceRange.duration)
        guard destRange.duration == expectedDuration else {
            throw .clipDurationMismatch
        }
        guard transform.isValid else {
            throw .invalidTransform
        }
        guard animation?.isValid(for: destRange.duration) ?? true else {
            throw .invalidAnimation
        }
        guard audio.isValid(for: destRange.duration) else {
            throw .invalidAudio
        }

        self.id = id
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.audioMode = audioMode
        self.speed = speed
        self.transform = transform
        self.blendMode = blendMode
        self.transitionOut = transitionOut
        self.animation = animation
        self.audio = audio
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
        case sourceRange
        case destRange
        case audioMode
        case speed
        case transform
        case blendMode
        case transitionOut
        case animation
        case audio
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(ClipID.self, forKey: .id)
        let assetID = try container.decode(AssetID.self, forKey: .assetID)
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
        let audio = try container.decode(
            ClipAudioSettings.self, forKey: .audio, default: .unity
        )

        do {
            try self.init(
                id: id,
                assetID: assetID,
                sourceRange: sourceRange,
                destRange: destRange,
                audioMode: audioMode,
                speed: speed,
                transform: transform,
                blendMode: blendMode,
                transitionOut: transitionOut,
                animation: animation,
                audio: audio
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .sourceRange,
                in: container,
                debugDescription: "Invalid clip: \(error)"
            )
        }
    }

    /// Defaults are omitted so v2 projects stay compact and v1-shaped clips
    /// keep decoding without a migration.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(assetID, forKey: .assetID)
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
