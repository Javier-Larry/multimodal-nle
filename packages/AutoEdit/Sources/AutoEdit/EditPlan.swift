import EditTools
import Foundation
import TimelineCore

public enum EditPlanError: Error, Equatable, Sendable {
    case emptyPlan
    case invalidShot(Int)
    case durationMismatch
    case musicDurationMismatch
    case invalidGain
    case unknownAsset(AssetID)
    case sourceOutOfRange(AssetID)
    case musicTooShort
    case assetTooShort(AssetID)
    case missingMusic
    case noUsableAssets
    case insufficientShots(needed: Int, available: Int)
}

/// One shot in a candidate plan: which asset, which slice, how long.
///
/// A plan never contains tool calls. It is data the deterministic compiler
/// turns into timeline operations, so every candidate can be inspected,
/// scored, and discarded before touching the user's timeline.
public struct EditPlanShot: Codable, Hashable, Sendable {
    public let assetID: AssetID
    public let sourceIn: RationalTime
    public let duration: RationalTime

    public init(assetID: AssetID, sourceIn: RationalTime, duration: RationalTime) {
        self.assetID = assetID
        self.sourceIn = sourceIn
        self.duration = duration
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case sourceIn = "source_in"
        case duration
    }
}

public struct EditPlanMusic: Codable, Hashable, Sendable {
    public let assetID: AssetID
    public let sourceIn: RationalTime
    public let duration: RationalTime
    public let gain: Double

    public init(
        assetID: AssetID,
        sourceIn: RationalTime = .zero,
        duration: RationalTime,
        gain: Double = 1
    ) {
        self.assetID = assetID
        self.sourceIn = sourceIn
        self.duration = duration
        self.gain = gain
    }

    private enum CodingKeys: String, CodingKey {
        case assetID = "asset_id"
        case sourceIn = "source_in"
        case duration
        case gain
    }
}

public struct EditPlan: Codable, Hashable, Sendable {
    public let name: String
    public let targetDuration: RationalTime
    public let shots: [EditPlanShot]
    public let music: EditPlanMusic?
    public let seed: UInt64

    public init(
        name: String,
        targetDuration: RationalTime,
        shots: [EditPlanShot],
        music: EditPlanMusic?,
        seed: UInt64
    ) throws(EditPlanError) {
        guard !shots.isEmpty else { throw .emptyPlan }
        guard targetDuration > .zero else { throw .durationMismatch }
        var total = RationalTime.zero
        for (index, shot) in shots.enumerated() {
            guard shot.duration > .zero, shot.sourceIn >= .zero else {
                throw .invalidShot(index)
            }
            do {
                total = try total + shot.duration
            } catch {
                throw .durationMismatch
            }
        }
        guard total == targetDuration else { throw .durationMismatch }
        if let music {
            guard music.duration == targetDuration else {
                throw .musicDurationMismatch
            }
            guard music.sourceIn >= .zero,
                  music.gain.isFinite,
                  (0...1).contains(music.gain) else {
                throw .invalidGain
            }
        }
        self.name = name
        self.targetDuration = targetDuration
        self.shots = shots
        self.music = music
        self.seed = seed
    }

    /// Cut positions on the destination timeline, excluding time zero and the
    /// final end. Beat alignment scores exactly these instants.
    public var cutTimes: [RationalTime] {
        var times: [RationalTime] = []
        var cursor = RationalTime.zero
        for shot in shots.dropLast() {
            guard let end = try? cursor + shot.duration else { break }
            times.append(end)
            cursor = end
        }
        return times
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case targetDuration = "target_duration"
        case shots
        case music
        case seed
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                name: try container.decode(String.self, forKey: .name),
                targetDuration: try container.decode(
                    RationalTime.self,
                    forKey: .targetDuration
                ),
                shots: try container.decode([EditPlanShot].self, forKey: .shots),
                music: try container.decodeIfPresent(
                    EditPlanMusic.self,
                    forKey: .music
                ),
                seed: try container.decode(UInt64.self, forKey: .seed)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .shots,
                in: container,
                debugDescription: "Invalid edit plan: \(error)"
            )
        }
    }
}
