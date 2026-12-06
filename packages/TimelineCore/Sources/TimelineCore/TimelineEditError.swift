/// Errors raised by L1 edit operations.
public enum TimelineEditError: Error, Equatable, Sendable {
    /// No clip with this ID exists in the project.
    case clipNotFound(ClipID)
    /// The proposed replacement violates a model invariant.
    case invalidClip(TimelineModelError)
}
