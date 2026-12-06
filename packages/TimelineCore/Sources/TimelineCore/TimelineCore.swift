/// Package marker for L1.
///
/// `RationalTime` and `TimeRange` are implemented. The project model and edit
/// semantics are specified in `docs/spec/timeline-core.md`; do not add partial
/// model types here without updating the spec first.
public enum TimelineCore {
    public static let version = "0.1.0"

    public static func versionString() -> String {
        version
    }
}
