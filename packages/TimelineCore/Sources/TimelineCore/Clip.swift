/// A placed piece of an asset.
///
/// The destination duration must equal the source duration in v0. Speed and
/// reverse effects are out of scope, so the two ranges stay in lockstep.
public struct Clip: Hashable, Sendable, Codable {
    public let id: ClipID
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange

    public init(
        id: ClipID = ClipID(),
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange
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
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case assetID
        case sourceRange
        case destRange
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(ClipID.self, forKey: .id)
        let assetID = try container.decode(AssetID.self, forKey: .assetID)
        let sourceRange = try container.decode(TimeRange.self, forKey: .sourceRange)
        let destRange = try container.decode(TimeRange.self, forKey: .destRange)

        do {
            try self.init(id: id, assetID: assetID, sourceRange: sourceRange, destRange: destRange)
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .sourceRange,
                in: container,
                debugDescription: "Invalid clip: \(error)"
            )
        }
    }
}
