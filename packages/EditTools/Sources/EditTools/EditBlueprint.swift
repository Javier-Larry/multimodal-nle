import Foundation
import TimelineCore

public enum EditBlueprintError: Error, Equatable, Sendable {
    case invalidBlueprint(String)
}

/// Where a slot must sit in the cut. Opening anchors start at 0; closing
/// anchors end at the last visual shot.
public enum BlueprintAnchor: String, Codable, Hashable, Sendable {
    case opening
    case closing
}

/// One required or optional beat of an editing blueprint. Slots are ordered;
/// a blueprint never carries pixels or tool calls, only structural intent.
public struct BlueprintSlot: Codable, Hashable, Sendable {
    public let id: String
    public let role: String
    public let required: Bool
    public let minimumSeconds: Double?
    public let maximumSeconds: Double?
    public let anchor: BlueprintAnchor?

    public init(
        id: String,
        role: String,
        required: Bool = true,
        minimumSeconds: Double? = nil,
        maximumSeconds: Double? = nil,
        anchor: BlueprintAnchor? = nil
    ) throws(EditBlueprintError) {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, trimmedID.count <= 60 else {
            throw .invalidBlueprint("slot id must be 1...60 characters")
        }
        guard !trimmedRole.isEmpty, trimmedRole.count <= 60 else {
            throw .invalidBlueprint("slot role must be 1...60 characters")
        }
        if let minimumSeconds {
            guard minimumSeconds.isFinite, minimumSeconds >= 0 else {
                throw .invalidBlueprint("slot minimumSeconds must be non-negative")
            }
        }
        if let maximumSeconds {
            guard maximumSeconds.isFinite, maximumSeconds > 0 else {
                throw .invalidBlueprint("slot maximumSeconds must be positive")
            }
        }
        if let minimumSeconds, let maximumSeconds,
           minimumSeconds > maximumSeconds {
            throw .invalidBlueprint("slot minimumSeconds exceeds maximumSeconds")
        }
        self.id = trimmedID
        self.role = trimmedRole
        self.required = required
        self.minimumSeconds = minimumSeconds
        self.maximumSeconds = maximumSeconds
        self.anchor = anchor
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case role
        case required
        case minimumSeconds = "minimum_seconds"
        case maximumSeconds = "maximum_seconds"
        case anchor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                id: try container.decode(String.self, forKey: .id),
                role: try container.decode(String.self, forKey: .role),
                required: try container.decodeIfPresent(
                    Bool.self,
                    forKey: .required
                ) ?? true,
                minimumSeconds: try container.decodeIfPresent(
                    Double.self,
                    forKey: .minimumSeconds
                ),
                maximumSeconds: try container.decodeIfPresent(
                    Double.self,
                    forKey: .maximumSeconds
                ),
                anchor: try container.decodeIfPresent(
                    BlueprintAnchor.self,
                    forKey: .anchor
                )
            )
        } catch let error as EditBlueprintError {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Invalid blueprint slot: \(error)"
                )
            )
        }
    }
}

/// Structural expectations for a cut: ordered slots, duration windows, anchors,
/// and asset variety. Plans remain free data; evaluation is deterministic.
public struct EditBlueprint: Codable, Hashable, Sendable {
    public let name: String
    /// Template or archetype this blueprint came from (e.g. `review`, `vlog`,
    /// `problemSolution`). Informal label, never used for control flow.
    public let template: String?
    public let targetDurationSeconds: Double?
    public let durationToleranceSeconds: Double
    public let slots: [BlueprintSlot]
    public let requireDistinctAdjacentAssets: Bool
    public let allowExtraShots: Bool

    public init(
        name: String,
        template: String? = nil,
        targetDurationSeconds: Double? = nil,
        durationToleranceSeconds: Double = 0.15,
        slots: [BlueprintSlot],
        requireDistinctAdjacentAssets: Bool = true,
        allowExtraShots: Bool = false
    ) throws(EditBlueprintError) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, trimmedName.count <= 80 else {
            throw .invalidBlueprint("blueprint name must be 1...80 characters")
        }
        guard !slots.isEmpty else {
            throw .invalidBlueprint("blueprint must have at least one slot")
        }
        var seen: Set<String> = []
        for slot in slots {
            guard seen.insert(slot.id).inserted else {
                throw .invalidBlueprint("duplicate slot id: \(slot.id)")
            }
        }
        if let targetDurationSeconds {
            guard targetDurationSeconds.isFinite, targetDurationSeconds > 0 else {
                throw .invalidBlueprint("targetDurationSeconds must be positive")
            }
        }
        guard durationToleranceSeconds.isFinite, durationToleranceSeconds >= 0 else {
            throw .invalidBlueprint("durationToleranceSeconds must be non-negative")
        }
        self.name = trimmedName
        self.template = template
        self.targetDurationSeconds = targetDurationSeconds
        self.durationToleranceSeconds = durationToleranceSeconds
        self.slots = slots
        self.requireDistinctAdjacentAssets = requireDistinctAdjacentAssets
        self.allowExtraShots = allowExtraShots
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case template
        case targetDurationSeconds = "target_duration_seconds"
        case durationToleranceSeconds = "duration_tolerance_seconds"
        case slots
        case requireDistinctAdjacentAssets = "require_distinct_adjacent_assets"
        case allowExtraShots = "allow_extra_shots"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                name: try container.decode(String.self, forKey: .name),
                template: try container.decodeIfPresent(String.self, forKey: .template),
                targetDurationSeconds: try container.decodeIfPresent(
                    Double.self,
                    forKey: .targetDurationSeconds
                ),
                durationToleranceSeconds: try container.decodeIfPresent(
                    Double.self,
                    forKey: .durationToleranceSeconds
                ) ?? 0.15,
                slots: try container.decode([BlueprintSlot].self, forKey: .slots),
                requireDistinctAdjacentAssets: try container.decodeIfPresent(
                    Bool.self,
                    forKey: .requireDistinctAdjacentAssets
                ) ?? true,
                allowExtraShots: try container.decodeIfPresent(
                    Bool.self,
                    forKey: .allowExtraShots
                ) ?? false
            )
        } catch let error as EditBlueprintError {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Invalid blueprint: \(error)"
                )
            )
        }
    }
}

/// One actual shot seen by blueprint evaluation. `role` is optional because a
/// timeline clip carries no role tag; planners supply it when they know it.
public struct BlueprintShot: Hashable, Sendable {
    public let role: String?
    public let clipID: ClipID?
    public let assetID: AssetID?
    public let startSeconds: Double
    public let durationSeconds: Double

    public init(
        role: String? = nil,
        clipID: ClipID? = nil,
        assetID: AssetID? = nil,
        startSeconds: Double,
        durationSeconds: Double
    ) {
        self.role = role
        self.clipID = clipID
        self.assetID = assetID
        self.startSeconds = startSeconds
        self.durationSeconds = durationSeconds
    }

    public var endSeconds: Double {
        startSeconds + durationSeconds
    }
}
