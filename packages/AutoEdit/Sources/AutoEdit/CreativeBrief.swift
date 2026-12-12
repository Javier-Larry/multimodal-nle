import EditTools
import Foundation
import TimelineCore

public enum CreativeBriefError: Error, Equatable, Sendable {
    case invalid(String)
}

/// Where the cut will be published. Drives the export frame size only; the
/// timeline stores no pixel geometry, so a later export can pick another
/// platform without re-editing.
public enum EditPlatform: String, CaseIterable, Codable, Hashable, Sendable {
    case horizontal16x9
    case vertical9x16
    case square1x1

    public var width: Int {
        switch self {
        case .horizontal16x9:
            1920
        case .vertical9x16:
            1080
        case .square1x1:
            1080
        }
    }

    public var height: Int {
        switch self {
        case .horizontal16x9:
            1080
        case .vertical9x16:
            1920
        case .square1x1:
            1080
        }
    }
}

/// High-level creative constraints. The brief is what the user states; the
/// planner searches inside it. It never contains tool calls or pixel-level
/// instructions, so the deterministic engine stays in charge of execution.
public struct CreativeBrief: Codable, Hashable, Sendable {
    public var title: String
    public var style: EditStyle
    public var pacing: EditPacing
    public var musicAssetID: AssetID?
    public var targetDuration: RationalTime
    public var platform: EditPlatform
    /// Assets that must appear at least once. Clips do not exist before the
    /// edit, so a brief can only pin media, not timeline positions.
    public var mustInclude: [AssetID]
    public var maxCandidates: Int
    public var seed: UInt64

    public init(
        title: String,
        style: EditStyle,
        pacing: EditPacing,
        musicAssetID: AssetID? = nil,
        targetDuration: RationalTime,
        platform: EditPlatform = .horizontal16x9,
        mustInclude: [AssetID] = [],
        maxCandidates: Int = 4,
        seed: UInt64 = 42
    ) throws(CreativeBriefError) {
        guard targetDuration > .zero else {
            throw .invalid("target_duration must be positive")
        }
        guard (1...8).contains(maxCandidates) else {
            throw .invalid("max_candidates must be between 1 and 8")
        }
        guard Set(mustInclude).count == mustInclude.count else {
            throw .invalid("must_include contains duplicate assets")
        }
        self.title = title
        self.style = style
        self.pacing = pacing
        self.musicAssetID = musicAssetID
        self.targetDuration = targetDuration
        self.platform = platform
        self.mustInclude = mustInclude
        self.maxCandidates = maxCandidates
        self.seed = seed
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case style
        case pacing
        case musicAssetID = "music_asset_id"
        case targetDuration = "target_duration"
        case platform
        case mustInclude = "must_include"
        case maxCandidates = "max_candidates"
        case seed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                title: try container.decode(String.self, forKey: .title),
                style: try container.decode(EditStyle.self, forKey: .style),
                pacing: try container.decode(EditPacing.self, forKey: .pacing),
                musicAssetID: try container.decodeIfPresent(
                    AssetID.self,
                    forKey: .musicAssetID
                ),
                targetDuration: try container.decode(
                    RationalTime.self,
                    forKey: .targetDuration
                ),
                platform: try container.decodeIfPresent(
                    EditPlatform.self,
                    forKey: .platform
                ) ?? .horizontal16x9,
                mustInclude: try container.decodeIfPresent(
                    [AssetID].self,
                    forKey: .mustInclude
                ) ?? [],
                maxCandidates: try container.decodeIfPresent(
                    Int.self,
                    forKey: .maxCandidates
                ) ?? 4,
                seed: try container.decodeIfPresent(UInt64.self, forKey: .seed) ?? 42
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .targetDuration,
                in: container,
                debugDescription: "Invalid brief: \(error)"
            )
        }
    }
}

/// Deterministic PRNG shared by candidate generation and refinement so a seed
/// plus a brief always reproduces the same plan.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
