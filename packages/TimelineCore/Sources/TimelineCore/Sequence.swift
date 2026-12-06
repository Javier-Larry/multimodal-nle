/// A single timeline with its own tracks and optional frame-rate override.
public struct Sequence: Hashable, Sendable, Codable {
    public let id: SequenceID
    public let name: String
    public let frameRate: RationalTime?
    public let tracks: [Track]

    public init(
        id: SequenceID = SequenceID(),
        name: String,
        frameRate: RationalTime? = nil,
        tracks: [Track] = []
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

        self.id = id
        self.name = name
        self.frameRate = frameRate
        self.tracks = tracks
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case frameRate
        case tracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(SequenceID.self, forKey: .id)
        let name = try container.decode(String.self, forKey: .name)
        let frameRate = try container.decodeIfPresent(RationalTime.self, forKey: .frameRate)
        let tracks = try container.decode([Track].self, forKey: .tracks)

        do {
            try self.init(id: id, name: name, frameRate: frameRate, tracks: tracks)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .tracks,
                in: container,
                debugDescription: "Invalid sequence: \(error)"
            )
        }
    }
}
