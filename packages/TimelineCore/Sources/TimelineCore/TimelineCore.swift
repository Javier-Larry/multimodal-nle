/// Package marker for L1.
///
/// `RationalTime`, `TimeRange`, the v0 Project/Sequence/Track/Clip model, and
/// `trimmingClip` are implemented. Insert, overwrite, and ripple are specified
/// in `docs/spec/timeline-core.md` and are not implemented yet.
public enum TimelineCore {
    public static let version = "0.1.0"

    public static func versionString() -> String {
        version
    }
}
