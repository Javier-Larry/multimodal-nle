extension Project {
    /// Inserts a clip at `destination` and shifts later clips on the target
    /// track right by its duration.
    ///
    /// Standard insert semantics: if `destination` falls inside an existing
    /// clip, that clip is split. The left part keeps its ID; the right part
    /// receives a new ID.
    public func insertingClip(
        assetID: AssetID,
        sourceRange: TimeRange,
        at destination: RationalTime,
        in sequenceID: SequenceID,
        track trackID: TrackID,
        id: ClipID = ClipID(),
        audioMode: ClipAudioMode = .embedded,
        transform: ClipTransform = .identity,
        blendMode: ClipBlendMode = .normal
    ) throws(TimelineEditError) -> Project {
        let location = try trackLocation(sequenceID: sequenceID, trackID: trackID)
        let targetTrack = sequences[location.sequenceIndex].tracks[location.trackIndex]
        guard !targetTrack.isLocked else {
            throw .trackLocked(targetTrack.id)
        }

        do {
            let track = targetTrack
            let duration = sourceRange.duration
            let newClip = try Clip(
                id: id,
                assetID: assetID,
                sourceRange: sourceRange,
                destRange: TimeRange(start: destination, end: destination + duration),
                audioMode: audioMode,
                transform: transform,
                blendMode: blendMode
            )

            var clips: [Clip] = []
            clips.reserveCapacity(track.clips.count + 2)
            var inserted = false

            for clip in track.clips {
                if clip.destRange.end <= destination {
                    clips.append(clip)
                } else if destination <= clip.destRange.start {
                    if !inserted {
                        clips.append(newClip)
                        inserted = true
                    }
                    clips.append(try shifted(clip, by: duration))
                } else {
                    clips.append(try leftRemainder(of: clip, endingAt: destination))
                    clips.append(newClip)
                    inserted = true
                    let right = try rightRemainder(
                        of: clip,
                        startingAt: destination,
                        id: ClipID()
                    )
                    clips.append(try shifted(right, by: duration))
                }
            }

            if !inserted {
                clips.append(newClip)
            }

            let newTrack = try track.replacingClips(clips)
            return try replacingTrack(at: location, with: newTrack)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Overwrites the destination range with a new clip.
    ///
    /// Existing clips are trimmed or split at the range boundaries; later clips
    /// do not shift. A split's left remainder keeps its ID and its right
    /// remainder receives a new ID.
    public func overwritingClip(
        assetID: AssetID,
        sourceRange: TimeRange,
        destRange: TimeRange,
        in sequenceID: SequenceID,
        track trackID: TrackID,
        id: ClipID = ClipID(),
        audioMode: ClipAudioMode = .embedded,
        transform: ClipTransform = .identity,
        blendMode: ClipBlendMode = .normal
    ) throws(TimelineEditError) -> Project {
        let location = try trackLocation(sequenceID: sequenceID, trackID: trackID)
        let targetTrack = sequences[location.sequenceIndex].tracks[location.trackIndex]
        guard !targetTrack.isLocked else {
            throw .trackLocked(targetTrack.id)
        }

        do {
            let track = targetTrack
            let newClip = try Clip(
                id: id,
                assetID: assetID,
                sourceRange: sourceRange,
                destRange: destRange,
                audioMode: audioMode,
                transform: transform,
                blendMode: blendMode
            )

            var clips: [Clip] = []
            clips.reserveCapacity(track.clips.count + 1)

            for clip in track.clips {
                let isBefore = clip.destRange.end <= destRange.start
                let isAfter = destRange.end <= clip.destRange.start
                if isBefore || isAfter {
                    clips.append(clip)
                    continue
                }

                let hasLeft = clip.destRange.start < destRange.start
                let hasRight = destRange.end < clip.destRange.end
                if hasLeft {
                    clips.append(try leftRemainder(of: clip, endingAt: destRange.start))
                }
                if hasRight {
                    clips.append(
                        try rightRemainder(
                            of: clip,
                            startingAt: destRange.end,
                            id: hasLeft ? ClipID() : clip.id
                        )
                    )
                }
            }

            let insertionIndex = clips.firstIndex { $0.destRange.start >= destRange.start }
                ?? clips.endIndex
            clips.insert(newClip, at: insertionIndex)

            let newTrack = try track.replacingClips(clips)
            return try replacingTrack(at: location, with: newTrack)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Removes a destination range from a track and closes the gap.
    ///
    /// Clips after the range shift left by its duration. Overlapping clips are
    /// trimmed or split; a split's right remainder receives a new ID.
    public func rippleDeletingRange(
        _ range: TimeRange,
        in sequenceID: SequenceID,
        track trackID: TrackID
    ) throws(TimelineEditError) -> Project {
        guard !range.isEmpty else {
            throw .emptyRange
        }

        let location = try trackLocation(sequenceID: sequenceID, trackID: trackID)
        let targetTrack = sequences[location.sequenceIndex].tracks[location.trackIndex]
        guard !targetTrack.isLocked else {
            throw .trackLocked(targetTrack.id)
        }

        do {
            let track = targetTrack
            let shift = try RationalTime.zero - range.duration

            var clips: [Clip] = []
            clips.reserveCapacity(track.clips.count + 1)

            for clip in track.clips {
                if clip.destRange.end <= range.start {
                    clips.append(clip)
                } else if range.end <= clip.destRange.start {
                    clips.append(try shifted(clip, by: shift))
                } else {
                    let hasLeft = clip.destRange.start < range.start
                    let hasRight = range.end < clip.destRange.end
                    if hasLeft {
                        clips.append(try leftRemainder(of: clip, endingAt: range.start))
                    }
                    if hasRight {
                        let right = try rightRemainder(
                            of: clip,
                            startingAt: range.end,
                            id: hasLeft ? ClipID() : clip.id
                        )
                        clips.append(try shifted(right, by: shift))
                    }
                }
            }

            let newTrack = try track.replacingClips(clips)
            return try replacingTrack(at: location, with: newTrack)
        } catch {
            throw mapEditError(error)
        }
    }
}

private struct TrackLocation {
    let sequenceIndex: Int
    let trackIndex: Int
}

func mapEditError(_ error: any Error) -> TimelineEditError {
    if let editError = error as? TimelineEditError {
        return editError
    }
    if let modelError = error as? TimelineModelError {
        return .invalidClip(modelError)
    }
    return .arithmeticOverflow
}

extension Project {
    private func trackLocation(
        sequenceID: SequenceID,
        trackID: TrackID
    ) throws(TimelineEditError) -> TrackLocation {
        guard let sequenceIndex = sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw .sequenceNotFound(sequenceID)
        }
        guard
            let trackIndex = sequences[sequenceIndex].tracks.firstIndex(where: { $0.id == trackID })
        else {
            throw .trackNotFound(trackID)
        }
        return TrackLocation(sequenceIndex: sequenceIndex, trackIndex: trackIndex)
    }

    private func replacingTrack(
        at location: TrackLocation,
        with track: Track
    ) throws(TimelineModelError) -> Project {
        var sequences = sequences
        let sequence = sequences[location.sequenceIndex]
        var tracks = sequence.tracks
        tracks[location.trackIndex] = track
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
    }
}

func shifted(_ clip: Clip, by delta: RationalTime) throws -> Clip {
    try Clip(
        id: clip.id,
        assetID: clip.assetID,
        sourceRange: clip.sourceRange,
        destRange: TimeRange(
            start: clip.destRange.start + delta,
            end: clip.destRange.end + delta
        ),
        audioMode: clip.audioMode,
        transform: clip.transform,
        blendMode: clip.blendMode,
        transitionOut: clip.transitionOut
    )
}

func leftRemainder(of clip: Clip, endingAt end: RationalTime) throws -> Clip {
    let offset = try end - clip.destRange.start
    let sourceEnd = try clip.sourceRange.start + offset
    return try Clip(
        id: clip.id,
        assetID: clip.assetID,
        sourceRange: TimeRange(start: clip.sourceRange.start, end: sourceEnd),
        destRange: TimeRange(start: clip.destRange.start, end: end),
        audioMode: clip.audioMode,
        transform: clip.transform,
        blendMode: clip.blendMode
    )
}

func rightRemainder(
    of clip: Clip,
    startingAt start: RationalTime,
    id: ClipID
) throws -> Clip {
    let offset = try start - clip.destRange.start
    let sourceStart = try clip.sourceRange.start + offset
    return try Clip(
        id: id,
        assetID: clip.assetID,
        sourceRange: TimeRange(start: sourceStart, end: clip.sourceRange.end),
        destRange: TimeRange(start: start, end: clip.destRange.end),
        audioMode: clip.audioMode,
        transform: clip.transform,
        blendMode: clip.blendMode,
        transitionOut: clip.transitionOut
    )
}
