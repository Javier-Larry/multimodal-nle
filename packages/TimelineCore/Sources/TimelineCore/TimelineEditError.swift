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
    /// The proposed edit violates a model invariant.
    case invalidClip(TimelineModelError)
    /// Splitting or shifting a range overflowed `RationalTime`.
    case arithmeticOverflow
}
