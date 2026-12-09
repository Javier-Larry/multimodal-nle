/// Errors raised by L1 edit operations.
public enum TimelineEditError: Error, Equatable, Sendable {
    /// No clip with this ID exists in the project.
    case clipNotFound(ClipID)
    /// No sequence with this ID exists in the project.
    case sequenceNotFound(SequenceID)
    /// No track with this ID exists in the target sequence.
    case trackNotFound(TrackID)
    /// A ripple delete range was empty.
    case emptyRange
    /// The razor point is not strictly inside the clip.
    case invalidSplitPoint(ClipID)
    /// A slip would move the source window outside the asset (or before zero).
    case sourceRangeOutsideAsset
    /// No marker with this ID exists in the target sequence.
    case markerNotFound(MarkerID)
    /// The target track is locked; every clip edit on it is rejected.
    case trackLocked(TrackID)
    /// A track with clips cannot be removed.
    case trackNotEmpty(TrackID)
    /// The proposed edit violates a model invariant.
    case invalidClip(TimelineModelError)
    /// Splitting or shifting a range overflowed `RationalTime`.
    case arithmeticOverflow
}
