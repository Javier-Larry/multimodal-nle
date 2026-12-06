import TimelineCore

/// Fixed sample project for the demo. Kept separate so the model class stays
/// about state and edits instead of fixture construction.
enum TimelineDemoSample {
    static func make(
        sequenceID: SequenceID,
        videoTrackID: TrackID,
        audioTrackID: TrackID
    ) -> Project {
        do {
            let videoTrack = try Track(
                id: videoTrackID,
                kind: .video,
                clips: [
                    try Clip(
                        assetID: AssetID(),
                        sourceRange: range(100, 104),
                        destRange: range(0, 4)
                    ),
                    try Clip(
                        assetID: AssetID(),
                        sourceRange: range(200, 204),
                        destRange: range(6, 10)
                    ),
                    try Clip(
                        assetID: AssetID(),
                        sourceRange: range(300, 305),
                        destRange: range(13, 18)
                    )
                ]
            )
            let audioTrack = try Track(
                id: audioTrackID,
                kind: .audio,
                clips: [
                    try Clip(
                        assetID: AssetID(),
                        sourceRange: range(400, 408),
                        destRange: range(0, 8)
                    ),
                    try Clip(
                        assetID: AssetID(),
                        sourceRange: range(500, 508),
                        destRange: range(10, 18)
                    )
                ]
            )
            let sequence = try Sequence(
                id: sequenceID,
                name: "Demo Sequence",
                tracks: [videoTrack, audioTrack]
            )
            return try Project(
                frameRate: RationalTime(num: 30, den: 1),
                sequences: [sequence]
            )
        } catch {
            preconditionFailure("Sample project must be valid: \(error)")
        }
    }

    private static func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
        try TimeRange(
            start: RationalTime(num: start, den: 1),
            end: RationalTime(num: end, den: 1)
        )
    }
}
