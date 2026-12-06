/// Package marker for L1.
///
/// `RationalTime`, `TimeRange`, the v0 Project/Sequence/Track/Clip model, and
/// trim/insert/overwrite/ripple edits are implemented. Undo and the agent tool
/// layer are specified in `docs/spec/` and are not implemented yet.
public enum TimelineCore {
    public static let version = "0.1.0"

    public static func versionString() -> String {
        version
    }
}
