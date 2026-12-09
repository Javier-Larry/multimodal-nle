import Foundation
import TimelineCore

public struct GetTimelineArgs: Codable, Sendable {
    public let sequenceID: SequenceID?

    public init(sequenceID: SequenceID? = nil) {
        self.sequenceID = sequenceID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
    }
}

public struct InsertClipArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destination: RationalTime
    public let clipID: ClipID?

    public init(
        sequenceID: SequenceID,
        trackID: TrackID,
        assetID: AssetID,
        sourceRange: TimeRange,
        destination: RationalTime,
        clipID: ClipID? = nil
    ) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destination = destination
        self.clipID = clipID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
        case assetID = "asset_id"
        case sourceRange = "source_range"
        case destination
        case clipID = "clip_id"
    }
}

public struct OverwriteClipArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let assetID: AssetID
    public let sourceRange: TimeRange
    public let destRange: TimeRange
    public let clipID: ClipID?

    public init(
        sequenceID: SequenceID,
        trackID: TrackID,
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange,
        clipID: ClipID? = nil
    ) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.assetID = assetID
        self.sourceRange = sourceRange
        self.destRange = destRange
        self.clipID = clipID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
        case assetID = "asset_id"
        case sourceRange = "source_range"
        case destRange = "dest_range"
        case clipID = "clip_id"
    }
}

public struct RippleDeleteArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let range: TimeRange

    public init(sequenceID: SequenceID, trackID: TrackID, range: TimeRange) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.range = range
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
        case range
    }
}

public struct TrimClipArgs: Codable, Sendable {
    public let clipID: ClipID
    public let sourceRange: TimeRange
    public let destRange: TimeRange

    public init(clipID: ClipID, sourceRange: TimeRange, destRange: TimeRange) {
        self.clipID = clipID
        self.sourceRange = sourceRange
        self.destRange = destRange
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case sourceRange = "source_range"
        case destRange = "dest_range"
    }
}

public struct SplitClipArgs: Codable, Sendable {
    public let clipID: ClipID
    public let splitTime: RationalTime

    public init(clipID: ClipID, splitTime: RationalTime) {
        self.clipID = clipID
        self.splitTime = splitTime
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case splitTime = "at"
    }
}

public struct SlideClipArgs: Codable, Sendable {
    public let clipID: ClipID
    public let destination: RationalTime

    public init(clipID: ClipID, destination: RationalTime) {
        self.clipID = clipID
        self.destination = destination
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case destination = "to"
    }
}

public struct SlipClipArgs: Codable, Sendable {
    public let clipID: ClipID
    public let delta: RationalTime
    public let assetRange: TimeRange?

    public init(clipID: ClipID, delta: RationalTime, assetRange: TimeRange? = nil) {
        self.clipID = clipID
        self.delta = delta
        self.assetRange = assetRange
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case delta = "by"
        case assetRange = "asset_range"
    }
}

public struct AddMarkerArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let time: RationalTime
    public let name: String?
    public let color: MarkerColor?

    public init(
        sequenceID: SequenceID,
        time: RationalTime,
        name: String? = nil,
        color: MarkerColor? = nil
    ) {
        self.sequenceID = sequenceID
        self.time = time
        self.name = name
        self.color = color
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case time
        case name
        case color
    }
}

public struct RemoveMarkerArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let markerID: MarkerID

    public init(sequenceID: SequenceID, markerID: MarkerID) {
        self.sequenceID = sequenceID
        self.markerID = markerID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case markerID = "marker_id"
    }
}

public struct AddTrackArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let kind: TrackKind
    public let name: String?

    public init(sequenceID: SequenceID, kind: TrackKind, name: String? = nil) {
        self.sequenceID = sequenceID
        self.kind = kind
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case kind
        case name
    }
}

public struct RemoveTrackArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID

    public init(sequenceID: SequenceID, trackID: TrackID) {
        self.sequenceID = sequenceID
        self.trackID = trackID
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
    }
}

public struct UpdateTrackArgs: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let name: String?
    public let isMuted: Bool?
    public let isHidden: Bool?
    public let isLocked: Bool?

    public init(
        sequenceID: SequenceID,
        trackID: TrackID,
        name: String? = nil,
        isMuted: Bool? = nil,
        isHidden: Bool? = nil,
        isLocked: Bool? = nil
    ) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.name = name
        self.isMuted = isMuted
        self.isHidden = isHidden
        self.isLocked = isLocked
    }

    private enum CodingKeys: String, CodingKey {
        case sequenceID = "sequence_id"
        case trackID = "track_id"
        case name
        case isMuted = "is_muted"
        case isHidden = "is_hidden"
        case isLocked = "is_locked"
    }
}
