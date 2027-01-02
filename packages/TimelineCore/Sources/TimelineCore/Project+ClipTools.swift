extension Project {
    /// Splits one clip at a razor point.
    ///
    /// The point must be strictly inside the clip. The left part keeps the
    /// original ID; the right part receives a fresh ID. Destination and source
    /// ranges stay in lockstep, matching the existing split semantics.
    public func splittingClip(
        _ clipID: ClipID,
        at time: RationalTime
    ) throws(TimelineEditError) -> Project {
        guard let location = clipLocation(for: clipID) else {
            throw .clipNotFound(clipID)
        }
        try ensureUnlocked(at: location)
        let clip = self.clip(at: location)
        guard clip.destRange.start < time, time < clip.destRange.end else {
            throw .invalidSplitPoint(clipID)
        }

        do {
            var clips = trackClips(at: location)
            clips[location.clipIndex] = try leftRemainder(of: clip, endingAt: time)
            clips.insert(
                try rightRemainder(of: clip, startingAt: time, id: ClipID()),
                at: location.clipIndex + 1
            )
            return try replacingClips(clips, at: location)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Moves a clip along the timeline without changing its content.
    ///
    /// Slide keeps `sourceRange` intact and rewrites only `destRange`. A move
    /// that would overlap a neighbor is rejected; v0 never pushes neighbors.
    public func slidingClip(
        _ clipID: ClipID,
        to destination: RationalTime
    ) throws(TimelineEditError) -> Project {
        guard let location = clipLocation(for: clipID) else {
            throw .clipNotFound(clipID)
        }
        try ensureUnlocked(at: location)
        let clip = self.clip(at: location)

        do {
            let delta = try destination - clip.destRange.start
            var clips = trackClips(at: location)
            clips[location.clipIndex] = try shifted(clip, by: delta)
            return try replacingClips(clips, at: location)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Shifts the source window inside a clip without moving it on the
    /// timeline.
    ///
    /// `assetRange` is supplied by the caller because L1 stores no asset
    /// metadata. When it is nil the only hard bound is the non-negative
    /// timeline; synthetic demo clips use that path.
    public func slippingClip(
        _ clipID: ClipID,
        by delta: RationalTime,
        within assetRange: TimeRange? = nil
    ) throws(TimelineEditError) -> Project {
        guard let location = clipLocation(for: clipID) else {
            throw .clipNotFound(clipID)
        }
        try ensureUnlocked(at: location)
        let clip = self.clip(at: location)

        do {
            let start = try clip.sourceRange.start + delta
            guard start >= .zero else {
                throw TimelineEditError.sourceRangeOutsideAsset
            }
            let end = try start + clip.sourceRange.duration
            if let assetRange {
                guard assetRange.start <= start, end <= assetRange.end else {
                    throw TimelineEditError.sourceRangeOutsideAsset
                }
            }

            let slipped = try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: TimeRange(start: start, end: end),
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: clip.animation,
                audio: clip.audio,
                color: clip.color,
                lut: clip.lut,
                chromaKey: clip.chromaKey,
                secondaryGrade: clip.secondaryGrade,
                masks: clip.masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
            var clips = trackClips(at: location)
            clips[location.clipIndex] = slipped
            return try replacingClips(clips, at: location)
        } catch {
            throw mapEditError(error)
        }
    }

    /// Adds a marker to one sequence.
    public func addingMarker(
        _ marker: Marker,
        to sequenceID: SequenceID
    ) throws(TimelineEditError) -> Project {
        guard let index = sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw .sequenceNotFound(sequenceID)
        }

        do {
            var sequences = sequences
            sequences[index] = try replacing(
                sequences[index],
                markers: sequences[index].markers + [marker]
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

    /// Removes a marker from one sequence.
    public func removingMarker(
        _ markerID: MarkerID,
        from sequenceID: SequenceID
    ) throws(TimelineEditError) -> Project {
        guard let index = sequences.firstIndex(where: { $0.id == sequenceID }) else {
            throw .sequenceNotFound(sequenceID)
        }
        let sequence = sequences[index]
        guard sequence.markers.contains(where: { $0.id == markerID }) else {
            throw .markerNotFound(markerID)
        }

        do {
            var sequences = sequences
            sequences[index] = try replacing(
                sequence,
                markers: sequence.markers.filter { $0.id != markerID }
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

extension Project {
    func ensureUnlocked(
        at location: ClipLocation
    ) throws(TimelineEditError) {
        let track = sequences[location.sequenceIndex].tracks[location.trackIndex]
        guard !track.isLocked else {
            throw .trackLocked(track.id)
        }
    }

    func clip(at location: ClipLocation) -> Clip {
        sequences[location.sequenceIndex]
            .tracks[location.trackIndex]
            .clips[location.clipIndex]
    }

    func trackClips(at location: ClipLocation) -> [Clip] {
        sequences[location.sequenceIndex]
            .tracks[location.trackIndex]
            .clips
    }

    func replacingClips(
        _ clips: [Clip],
        at location: ClipLocation
    ) throws(TimelineEditError) -> Project {
        do {
            var sequences = sequences
            let sequence = sequences[location.sequenceIndex]
            var tracks = sequence.tracks
            let track = tracks[location.trackIndex]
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

    private func replacing(
        _ sequence: Sequence,
        markers: [Marker]
    ) throws(TimelineModelError) -> Sequence {
        try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: sequence.tracks,
            markers: markers
        )
    }
}
