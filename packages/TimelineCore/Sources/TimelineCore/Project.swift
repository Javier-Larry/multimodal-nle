/// The root document of an L1 project.
///
/// `frameRate` is the default for sequences that do not override it. Clip IDs
/// are unique across the whole project so an agent can address any clip with
/// its ID alone.
public struct Project: Hashable, Sendable, Codable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let frameRate: RationalTime
    public let sequences: [Sequence]

    public init(
        schemaVersion: Int = Project.currentSchemaVersion,
        frameRate: RationalTime,
        sequences: [Sequence] = []
    ) throws(TimelineModelError) {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw .unsupportedSchemaVersion(schemaVersion)
        }
        guard frameRate > .zero else {
            throw .nonPositiveFrameRate
        }

        var seenSequenceIDs = Set<SequenceID>()
        var seenClipIDs = Set<ClipID>()
        for sequence in sequences {
            guard seenSequenceIDs.insert(sequence.id).inserted else {
                throw .duplicateSequenceID(sequence.id)
            }
            for track in sequence.tracks {
                for clip in track.clips {
                    guard seenClipIDs.insert(clip.id).inserted else {
                        throw .duplicateClipID(clip.id)
                    }
                }
            }
        }

        self.schemaVersion = schemaVersion
        self.frameRate = frameRate
        self.sequences = sequences
    }

    public func effectiveFrameRate(for sequence: Sequence) -> RationalTime {
        sequence.frameRate ?? frameRate
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case frameRate
        case sequences
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let frameRate = try container.decode(RationalTime.self, forKey: .frameRate)
        let sequences = try container.decode([Sequence].self, forKey: .sequences)

        // v1 lacked track names/flags. Decoding with defaults upgrades it in
        // memory; re-encoding writes v2.
        guard schemaVersion == 1 || schemaVersion == Self.currentSchemaVersion else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Unsupported schema version: \(schemaVersion)"
            )
        }

        do {
            try self.init(
                schemaVersion: Self.currentSchemaVersion,
                frameRate: frameRate,
                sequences: sequences
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: container,
                debugDescription: "Invalid project: \(error)"
            )
        }
    }
}
