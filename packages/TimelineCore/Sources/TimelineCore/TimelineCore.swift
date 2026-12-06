/// Package marker for L1.
///
/// `RationalTime`, `TimeRange`, and the v0 Project/Sequence/Track/Clip model
/// are implemented. Edit semantics are specified in
/// `docs/spec/timeline-core.md` and are not implemented yet.
public enum TimelineCore {
    public static let version = "0.1.0"

    public static func versionString() -> String {
        version
    }
}
