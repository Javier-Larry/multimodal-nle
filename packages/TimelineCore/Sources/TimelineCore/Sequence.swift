/// A single timeline with its own tracks and optional frame-rate override.
public struct Sequence: Hashable, Sendable, Codable {
    public let id: SequenceID
    public let name: String
    public let frameRate: RationalTime?
    public let tracks: [Track]
    public let markers: [Marker]

    public init(
        id: SequenceID = SequenceID(),
        name: String,
        frameRate: RationalTime? = nil,
        tracks: [Track] = [],
        markers: [Marker] = []
    ) throws(TimelineModelError) {
        if let frameRate, frameRate <= .zero {
            throw .nonPositiveFrameRate
        }

        var seenIDs = Set<TrackID>()
        for track in tracks {
            guard seenIDs.insert(track.id).inserted else {
                throw .duplicateTrackID(track.id)
            }
        }

        var seenMarkerIDs = Set<MarkerID>()
        for marker in markers {
            guard seenMarkerIDs.insert(marker.id).inserted else {
                throw .duplicateMarkerID(marker.id)
            }
        }

        self.id = id
        self.name = name
        self.frameRate = frameRate
        self.tracks = tracks
        self.markers = markers
    }

    /// Furthest clip end on any track. Nested clips already carry their
    /// destination window, so this needs no recursion.
    public var duration: RationalTime {
        tracks
            .flatMap(\.clips)
            .map(\.destRange.end)
            .max() ?? .zero
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case frameRate
        case tracks
        case markers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(SequenceID.self, forKey: .id)
        let name = try container.decode(String.self, forKey: .name)
        let frameRate = try container.decodeIfPresent(RationalTime.self, forKey: .frameRate)
        let tracks = try container.decode([Track].self, forKey: .tracks)
        let markers = try container.decodeIfPresent([Marker].self, forKey: .markers) ?? []

        do {
            try self.init(
                id: id,
                name: name,
                frameRate: frameRate,
                tracks: tracks,
                markers: markers
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .tracks,
                in: container,
                debugDescription: "Invalid sequence: \(error)"
            )
        }
    }

    /// Empty markers are omitted so projects without markers keep the v1 shape.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(frameRate, forKey: .frameRate)
        try container.encode(tracks, forKey: .tracks)
        if !markers.isEmpty {
            try container.encode(markers, forKey: .markers)
        }
    }
}
