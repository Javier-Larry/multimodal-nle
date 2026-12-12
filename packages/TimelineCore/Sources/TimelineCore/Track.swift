/// Whether a track carries video or audio.
public enum TrackKind: String, Hashable, Sendable, Codable, CaseIterable {
    case video
    case audio
}

/// An ordered, non-overlapping list of clips.
///
/// Positive gaps are allowed and represent black/silence. A zero gap means the
/// clips are adjacent. Sequence order is display order: video tracks earlier in
/// the array render on top of later ones.
public struct Track: Hashable, Sendable, Codable {
    public let id: TrackID
    public let kind: TrackKind
    public let name: String
    public let isMuted: Bool
    public let isHidden: Bool
    public let isLocked: Bool
    public let clips: [Clip]

    public init(
        id: TrackID = TrackID(),
        kind: TrackKind,
        name: String = "",
        isMuted: Bool = false,
        isHidden: Bool = false,
        isLocked: Bool = false,
        clips: [Clip] = []
    ) throws(TimelineModelError) {
        var seenIDs = Set<ClipID>()
        var previousEnd: RationalTime?

        for (index, clip) in clips.enumerated() {
            guard seenIDs.insert(clip.id).inserted else {
                throw .duplicateClipID(clip.id)
            }
            if let previousEnd, clip.destRange.start < previousEnd {
                throw .overlappingClips
            }
            previousEnd = clip.destRange.end

            if clip.sourceKind == .sequence {
                guard kind == .video else {
                    throw .nestedClipOnAudioTrack(clip.id)
                }
            }

            guard let transition = clip.transitionOut else { continue }
            guard kind == .video, index + 1 < clips.count else {
                throw .invalidTransition
            }
            let next = clips[index + 1]
            guard next.sourceKind != .sequence else {
                throw .invalidNestedTransition
            }
            guard next.destRange.start == clip.destRange.end else {
                throw .invalidTransition
            }
            // Transition duration is timeline time, so speed-scaled clips must
            // compare against destination durations, not source media lengths.
            guard
                transition.duration <= clip.destRange.duration,
                transition.duration <= next.destRange.duration
            else {
                throw .invalidTransition
            }
        }

        self.id = id
        self.kind = kind
        self.name = name
        self.isMuted = isMuted
        self.isHidden = isHidden
        self.isLocked = isLocked
        self.clips = clips
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case name
        case isMuted
        case isHidden
        case isLocked
        case clips
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(TrackID.self, forKey: .id)
        let kind = try container.decode(TrackKind.self, forKey: .kind)
        let name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        let isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        let isHidden = try container.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        let isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        let clips = try container.decode([Clip].self, forKey: .clips)

        do {
            try self.init(
                id: id,
                kind: kind,
                name: name,
                isMuted: isMuted,
                isHidden: isHidden,
                isLocked: isLocked,
                clips: clips
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .clips,
                in: container,
                debugDescription: "Invalid track: \(error)"
            )
        }
    }

    /// Returns a copy with new clips while preserving name, mute, hide, and
    /// lock flags. Edit operations use this so they never silently reset
    /// track state.
    func replacingClips(_ clips: [Clip]) throws(TimelineModelError) -> Track {
        try Track(
            id: id,
            kind: kind,
            name: name,
            isMuted: isMuted,
            isHidden: isHidden,
            isLocked: isLocked,
            clips: clips
        )
    }

    /// Defaults are omitted so v1-shaped projects stay compact and readable.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(clips, forKey: .clips)
        if !name.isEmpty {
            try container.encode(name, forKey: .name)
        }
        if isMuted {
            try container.encode(true, forKey: .isMuted)
        }
        if isHidden {
            try container.encode(true, forKey: .isHidden)
        }
        if isLocked {
            try container.encode(true, forKey: .isLocked)
        }
    }
}
