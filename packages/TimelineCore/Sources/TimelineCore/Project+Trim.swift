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
            clips[location.clipIndex] = try trimmed(
                clips[location.clipIndex],
                sourceRange: sourceRange,
                destRange: destRange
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
            throw mapEditError(error)
        }
    }

    /// Keyframes and fades follow the media, not the clip boundary: trimming
    /// the head shifts them with the new source start.
    private func trimmed(
        _ clip: Clip,
        sourceRange: TimeRange,
        destRange: TimeRange
    ) throws -> Clip {
        let sourceOffset = try sourceRange.start - clip.sourceRange.start
        let localStart = try clip.speed.destinationDuration(forSource: sourceOffset)
        let window = try TimeRange(
            start: localStart,
            end: localStart + destRange.duration
        )
        return try Clip(
            id: clip.id,
            assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
            sourceRange: sourceRange,
            destRange: destRange,
            audioMode: clip.audioMode,
            speed: clip.speed,
            transform: clip.transform,
            blendMode: clip.blendMode,
            transitionOut: clip.transitionOut,
            animation: try clip.animation?.windowed(window),
            audio: try clip.audio.windowed(
                window,
                oldDuration: clip.destRange.duration
            ),
            color: clip.color,
            lut: clip.lut,
            chromaKey: clip.chromaKey,
            secondaryGrade: clip.secondaryGrade,
            masks: try clip.masks.map {
                try $0.windowed(window, oldDuration: clip.destRange.duration)
            },
            effects: clip.effects,
            linkGroupID: clip.linkGroupID
        )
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
