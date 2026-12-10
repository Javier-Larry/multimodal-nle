extension Project {
    /// Returns a new project with one clip's source and destination ranges
    /// replaced.
    ///
    /// The caller supplies both ranges because v0 has no implicit trim anchor.
    /// The clip keeps its ID, asset, sequence, and track; an edit that would
    /// overlap a neighbor is rejected rather than trimming the neighbor.
    public func trimmingClip(
        _ clipID: ClipID,
        sourceRange: TimeRange,
        destRange: TimeRange
    ) throws(TimelineEditError) -> Project {
        guard let location = clipLocation(for: clipID) else {
            throw .clipNotFound(clipID)
        }
        let lockedTrack = sequences[location.sequenceIndex].tracks[location.trackIndex]
        guard !lockedTrack.isLocked else {
            throw .trackLocked(lockedTrack.id)
        }

        do {
            var sequences = sequences
            let sequence = sequences[location.sequenceIndex]
            var tracks = sequence.tracks
            let track = tracks[location.trackIndex]
            var clips = track.clips
            let clip = clips[location.clipIndex]

            clips[location.clipIndex] = try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceRange: sourceRange,
                destRange: destRange,
                audioMode: clip.audioMode,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut
            )
            tracks[location.trackIndex] = try track.replacingClips(clips)
            sequences[location.sequenceIndex] = try Sequence(
                id: sequence.id,
                name: sequence.name,
                frameRate: sequence.frameRate,
                tracks: tracks,
                markers: sequence.markers
            )

            return try Project(
                schemaVersion: schemaVersion,
                frameRate: frameRate,
                sequences: sequences
            )
        } catch {
            throw .invalidClip(error)
        }
    }

    /// Global clip IDs make the lookup independent of sequence and track.
    func clipLocation(for clipID: ClipID) -> ClipLocation? {
        for (sequenceIndex, sequence) in sequences.enumerated() {
            for (trackIndex, track) in sequence.tracks.enumerated() {
                if let clipIndex = track.clips.firstIndex(where: { $0.id == clipID }) {
                    return ClipLocation(
                        sequenceIndex: sequenceIndex,
                        trackIndex: trackIndex,
                        clipIndex: clipIndex
                    )
                }
            }
        }
        return nil
    }
}

struct ClipLocation {
    let sequenceIndex: Int
    let trackIndex: Int
    let clipIndex: Int
}
