import Foundation
import Testing
import TimelineCore

func nestedRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

func makeNestedClip(
    sequenceID: SequenceID,
    sourceRange: TimeRange,
    destStart: Int64,
    destEnd: Int64,
    audioMode: ClipAudioMode = .embedded
) throws -> Clip {
    try Clip(
        assetID: AssetID(),
        sourceKind: .sequence,
        nestedSequenceID: sequenceID,
        sourceRange: sourceRange,
        destRange: try nestedRange(destStart, destEnd),
        audioMode: audioMode
    )
}

func makeNestedVideoClip(assetID: AssetID = AssetID()) throws -> Clip {
    try Clip(
        assetID: assetID,
        sourceRange: try nestedRange(0, 4),
        destRange: try nestedRange(0, 4)
    )
}

func makeChildSequence(
    id: SequenceID,
    duration: Int64 = 4
) throws -> Sequence {
    let clip = try Clip(
        assetID: AssetID(),
        sourceRange: try nestedRange(0, duration),
        destRange: try nestedRange(0, duration)
    )
    return try Sequence(
        id: id,
        name: "Child",
        tracks: [try Track(kind: .video, clips: [clip])]
    )
}
