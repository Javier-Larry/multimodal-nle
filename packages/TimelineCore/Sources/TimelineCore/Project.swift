/// The root document of an L1 project.
///
/// `frameRate` is the default for sequences that do not override it. Clip IDs
/// are unique across the whole project so an agent can address any clip with
/// its ID alone.
public struct Project: Hashable, Sendable, Codable {
    public static let currentSchemaVersion = 3

    /// Deep nesting multiplies render work on every frame, so the model caps
    /// how many sequence hops one composition may take.
    public static let maxNestingDepth = 8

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

        try Self.validateNesting(sequences)

        self.schemaVersion = schemaVersion
        self.frameRate = frameRate
        self.sequences = sequences
    }

    /// Nested clips are project-wide references, so only the root can verify
    /// that targets exist, do not form cycles, and stay inside the child.
    private static func validateNesting(
        _ sequences: [Sequence]
    ) throws(TimelineModelError) {
        var byID: [SequenceID: Sequence] = [:]
        for sequence in sequences {
            byID[sequence.id] = sequence
        }
        let durations = Dictionary(
            uniqueKeysWithValues: sequences.map { ($0.id, $0.duration) }
        )

        enum VisitState {
            case visiting
            case done
        }
        var state: [SequenceID: VisitState] = [:]

        func visit(_ sequenceID: SequenceID, depth: Int) throws(TimelineModelError) {
            if state[sequenceID] == .visiting {
                throw .nestedSequenceCycle
            }
            if state[sequenceID] == .done {
                return
            }
            guard depth <= maxNestingDepth else {
                throw .nestedSequenceTooDeep
            }
            guard let sequence = byID[sequenceID] else {
                throw .sequenceReferenceMissing
            }
            state[sequenceID] = .visiting
            for clip in sequence.tracks.flatMap(\.clips) where clip.sourceKind == .sequence {
                guard
                    let childID = clip.nestedSequenceID,
                    let childDuration = durations[childID]
                else {
                    throw .sequenceReferenceMissing
                }
                guard
                    clip.sourceRange.start >= .zero,
                    clip.sourceRange.end <= childDuration
                else {
                    throw .nestedSequenceWindowOutOfRange
                }
                try visit(childID, depth: depth + 1)
            }
            state[sequenceID] = .done
        }

        for sequence in sequences {
            try visit(sequence.id, depth: 0)
        }
    }

    public func effectiveFrameRate(for sequence: Sequence) -> RationalTime {
        sequence.frameRate ?? frameRate
    }

    /// The first sequence that no clip references. Opening a project should
    /// land here rather than on a child that happens to be stored first.
    public var rootSequenceID: SequenceID? {
        let referenced = Set(
            sequences
                .flatMap(\.tracks)
                .flatMap(\.clips)
                .compactMap(\.nestedSequenceID)
        )
        return sequences.first { !referenced.contains($0.id) }?.id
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
        // v3 only adds nested-sequence fields, so older documents upgrade in
        // memory the same way v1 did.
        guard (1...Self.currentSchemaVersion).contains(schemaVersion) else {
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
