extension Project {
    /// Adds an empty track. Video tracks go on top (earlier in display order);
    /// audio tracks go below.
    public func addingTrack(
        kind: TrackKind,
        name: String = "",
        in sequenceID: SequenceID
    ) throws(TimelineEditError) -> Project {
        guard let index = sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw .sequenceNotFound(sequenceID)
        }

        do {
            let track = try Track(kind: kind, name: name)
            var tracks = sequences[index].tracks
            if kind == .video {
                tracks.insert(track, at: 0)
            } else {
                tracks.append(track)
            }
            return try replacingTracks(tracks, in: index)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Removes an empty track. A track with clips is rejected so an edit can
    /// never silently discard media.
    public func removingTrack(
        _ trackID: TrackID,
        in sequenceID: SequenceID
    ) throws(TimelineEditError) -> Project {
        guard let index = sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw .sequenceNotFound(sequenceID)
        }
        guard
            let trackIndex = sequences[index].tracks.firstIndex(where: { $0.id == trackID })
        else {
            throw .trackNotFound(trackID)
        }

        let track = sequences[index].tracks[trackIndex]
        guard track.clips.isEmpty else {
            throw .trackNotEmpty(trackID)
        }

        do {
            var tracks = sequences[index].tracks
            tracks.remove(at: trackIndex)
            return try replacingTracks(tracks, in: index)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Updates only the fields that are non-nil.
    public func updatingTrack(
        _ trackID: TrackID,
        in sequenceID: SequenceID,
        name: String? = nil,
        isMuted: Bool? = nil,
        isHidden: Bool? = nil,
        isLocked: Bool? = nil
    ) throws(TimelineEditError) -> Project {
        guard let index = sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw .sequenceNotFound(sequenceID)
        }
        guard
            let trackIndex = sequences[index].tracks.firstIndex(where: { $0.id == trackID })
        else {
            throw .trackNotFound(trackID)
        }

        let track = sequences[index].tracks[trackIndex]
        do {
            var tracks = sequences[index].tracks
            tracks[trackIndex] = try Track(
                id: track.id,
                kind: track.kind,
                name: name ?? track.name,
                isMuted: isMuted ?? track.isMuted,
                isHidden: isHidden ?? track.isHidden,
                isLocked: isLocked ?? track.isLocked,
                clips: track.clips
            )
            return try replacingTracks(tracks, in: index)
        } catch {
            throw mapEditError(error)
        }
    }

    private func replacingTracks(
        _ tracks: [Track],
        in sequenceIndex: Int
    ) throws(TimelineEditError) -> Project {
        do {
            var sequences = sequences
            let sequence = sequences[sequenceIndex]
            sequences[sequenceIndex] = try Sequence(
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
}
