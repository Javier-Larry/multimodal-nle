/// Whether a track carries video or audio.
public enum TrackKind: String, Hashable, Sendable, Codable, CaseIterable {
    case video
    case audio
}

/// An ordered, non-overlapping list of clips.
///
/// Positive gaps are allowed and represent black/silence. A zero gap means the
/// clips are adjacent.
public struct Track: Hashable, Sendable, Codable {
    public let id: TrackID
    public let kind: TrackKind
    public let clips: [Clip]

    public init(
        id: TrackID = TrackID(),
        kind: TrackKind,
        clips: [Clip] = []
    ) throws(TimelineModelError) {
        var seenIDs = Set<ClipID>()
        var previousEnd: RationalTime?

        for clip in clips {
            guard seenIDs.insert(clip.id).inserted else {
                throw .duplicateClipID(clip.id)
            }
            if let previousEnd, clip.destRange.start < previousEnd {
                throw .overlappingClips
            }
            previousEnd = clip.destRange.end
        }

        self.id = id
        self.kind = kind
        self.clips = clips
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case clips
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(TrackID.self, forKey: .id)
        let kind = try container.decode(TrackKind.self, forKey: .kind)
        let clips = try container.decode([Clip].self, forKey: .clips)

        do {
            try self.init(id: id, kind: kind, clips: clips)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .clips,
                in: container,
                debugDescription: "Invalid track: \(error)"
            )
        }
    }
}
