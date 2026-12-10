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
/// The destination duration must equal the source duration in v0. Speed and
/// reverse effects are out of scope, so the two ranges stay in lockstep.
public struct Clip: Hashable, Sendable, Codable {
    public let id: ClipID
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let audioMode: ClipAudioMode

    public init(
        id: ClipID = ClipID(),
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange,
        audioMode: ClipAudioMode = .embedded
    ) throws(TimelineModelError) {
        guard sourceRange.duration > .zero else {
            throw .emptySourceRange
        }
        guard sourceRange.duration == destRange.duration else {
            throw .clipDurationMismatch
        }

        self.id = id
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.audioMode = audioMode
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case assetID
        case sourceRange
        case destRange
        case audioMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(ClipID.self, forKey: .id)
        let assetID = try container.decode(AssetID.self, forKey: .assetID)
        let sourceRange = try container.decode(TimeRange.self, forKey: .sourceRange)
        let destRange = try container.decode(TimeRange.self, forKey: .destRange)
        let audioMode = try container.decodeIfPresent(
            ClipAudioMode.self,
            forKey: .audioMode
        ) ?? .embedded

        do {
            try self.init(
                id: id,
                assetID: assetID,
                sourceRange: sourceRange,
                destRange: destRange,
                audioMode: audioMode
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .sourceRange,
                in: container,
                debugDescription: "Invalid clip: \(error)"
            )
        }
    }

    /// The default is omitted so v2 projects stay compact and v1-shaped clips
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
    }
}
