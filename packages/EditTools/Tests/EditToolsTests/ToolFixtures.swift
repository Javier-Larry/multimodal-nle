import Foundation
import TimelineCore

let sequenceUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
let videoTrackUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
let audioTrackUUID = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"
let assetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
let planUUID = "99999999-9999-4999-8999-999999999999"

let sequenceID = SequenceID(
    rawValue: UUID(uuidString: sequenceUUID) ?? UUID()
)
let videoTrackID = TrackID(
    rawValue: UUID(uuidString: videoTrackUUID) ?? UUID()
)
let audioTrackID = TrackID(
    rawValue: UUID(uuidString: audioTrackUUID) ?? UUID()
)
let assetID = AssetID(
    rawValue: UUID(uuidString: assetUUID) ?? UUID()
)

func time(_ num: Int64, den: Int64 = 1) throws -> RationalTime {
    try RationalTime(num: num, den: den)
}

func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: time(start), end: time(end))
}

func makeProject() throws -> Project {
    let first = try Clip(
        assetID: assetID,
        sourceRange: range(100, 110),
        destRange: range(0, 10)
    )
    let second = try Clip(
        assetID: assetID,
        sourceRange: range(200, 210),
        destRange: range(20, 30)
    )
    let audio = try Clip(
        assetID: assetID,
        sourceRange: range(300, 310),
        destRange: range(0, 10)
    )
    let video = try Track(
        id: videoTrackID,
        kind: .video,
        clips: [first, second]
    )
    let audioTrack = try Track(
        id: audioTrackID,
        kind: .audio,
        clips: [audio]
    )
    let sequence = try Sequence(
        id: sequenceID,
        name: "Sequence 1",
        tracks: [video, audioTrack]
    )
    return try Project(frameRate: time(24), sequences: [sequence])
}

func clipIDs(in project: Project) throws -> [ClipID] {
    project.sequences
        .first { $0.id == sequenceID }?
        .tracks
        .flatMap(\.clips)
        .map(\.id) ?? []
}

func videoClipIDs(in project: Project) throws -> [ClipID] {
    project.sequences
        .first { $0.id == sequenceID }?
        .tracks
        .first { $0.id == videoTrackID }?
        .clips
        .map(\.id) ?? []
}
