import TimelineCore

/// L2 package marker.
///
/// Playback, AVFoundation export, and project documents are implemented; the
/// Metal `Compositor` backend is specified in `docs/spec/render-pipeline.md` and
/// lands in M4.1.
public enum RenderPipeline {
    public static let version = "0.1.0"
    public static let timelineVersion = TimelineCore.version
}
