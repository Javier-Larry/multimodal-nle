import Foundation
import Testing
import TimelineCore

let editAssetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
let editSecondAssetUUID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
let editSequenceUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
let editVideoTrackUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
let editAudioTrackUUID = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"
let editFirstClipUUID = "11111111-1111-4111-8111-111111111111"
let editSecondClipUUID = "22222222-2222-4222-8222-222222222222"
let editAudioClipUUID = "33333333-3333-4333-8333-333333333333"
let editNewClipUUID = "44444444-4444-4444-8444-444444444444"

func editRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try editRangeDen(start, end, den: 1)
}

func editRangeDen(_ start: Int64, _ end: Int64, den: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: den),
        end: RationalTime(num: end, den: den)
    )
}

func editTime(_ seconds: Int64) throws -> RationalTime {
    try RationalTime(num: seconds, den: 1)
}

func editAssetID() throws -> AssetID {
    AssetID(rawValue: try #require(UUID(uuidString: editAssetUUID)))
}

func editSecondAssetID() throws -> AssetID {
    AssetID(rawValue: try #require(UUID(uuidString: editSecondAssetUUID)))
}

func editSequenceID() throws -> SequenceID {
    SequenceID(rawValue: try #require(UUID(uuidString: editSequenceUUID)))
}

func editVideoTrackID() throws -> TrackID {
    TrackID(rawValue: try #require(UUID(uuidString: editVideoTrackUUID)))
}

func editAudioTrackID() throws -> TrackID {
    TrackID(rawValue: try #require(UUID(uuidString: editAudioTrackUUID)))
}

func editFirstClipID() throws -> ClipID {
    ClipID(rawValue: try #require(UUID(uuidString: editFirstClipUUID)))
}

func editSecondClipID() throws -> ClipID {
    ClipID(rawValue: try #require(UUID(uuidString: editSecondClipUUID)))
}

func editNewClipID() throws -> ClipID {
    ClipID(rawValue: try #require(UUID(uuidString: editNewClipUUID)))
}

func makeEditProject() throws -> Project {
    let first = try Clip(
        id: editFirstClipID(),
        assetID: editAssetID(),
        sourceRange: editRange(100, 110),
        destRange: editRange(0, 10)
    )
    let second = try Clip(
        id: editSecondClipID(),
        assetID: editSecondAssetID(),
        sourceRange: editRange(200, 210),
        destRange: editRange(20, 30)
    )
    let audio = try Clip(
        id: ClipID(rawValue: try #require(UUID(uuidString: editAudioClipUUID))),
        assetID: editAssetID(),
        sourceRange: editRange(0, 10),
        destRange: editRange(0, 10)
    )

    let videoTrack = try Track(id: editVideoTrackID(), kind: .video, clips: [first, second])
    let audioTrack = try Track(id: editAudioTrackID(), kind: .audio, clips: [audio])
    let sequence = try Sequence(
        id: editSequenceID(),
        name: "Sequence 1",
        tracks: [videoTrack, audioTrack]
    )

    return try Project(frameRate: RationalTime(num: 24, den: 1), sequences: [sequence])
}

func editClips(in trackID: TrackID, of project: Project) throws -> [Clip] {
    let sequenceID = try editSequenceID()
    let sequence = try #require(project.sequences.first { $0.id == sequenceID })
    let track = try #require(sequence.tracks.first { $0.id == trackID })
    return track.clips
}

func editVideoClips(in project: Project) throws -> [Clip] {
    try editClips(in: editVideoTrackID(), of: project)
}

func editAudioClips(in project: Project) throws -> [Clip] {
    try editClips(in: editAudioTrackID(), of: project)
}
