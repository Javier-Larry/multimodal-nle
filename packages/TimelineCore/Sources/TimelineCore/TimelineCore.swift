/// Placeholder for the L1 package.
///
/// The timeline data model and edit semantics are specified in
/// `docs/spec/timeline-core.md`. They are intentionally not implemented in the
/// scaffold; do not add partial model types here without updating the spec first.
public enum TimelineCore {
    public static let version = "0.1.0"

    public static func versionString() -> String {
        version
    }
}
