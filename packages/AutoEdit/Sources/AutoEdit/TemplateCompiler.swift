import CoreGraphics
import CoreText
import EditTools
import Foundation
import TimelineCore

/// Compiles a template plan into ordinary timeline clips: V3 text, V2 B-roll,
/// V1 speech/visuals, A1 music. Motion and entrances are plain keyframes, so a
/// user can edit them like any hand-made animation.
public struct CompiledTemplate: Sendable {
    public let plan: TemplatePlan
    public let project: Project
    public let sequence: Sequence
    public let assets: [AssetID: URL]
    public let durations: [AssetID: RationalTime]

    public init(
        plan: TemplatePlan,
        project: Project,
        sequence: Sequence,
        assets: [AssetID: URL],
        durations: [AssetID: RationalTime]
    ) {
        self.plan = plan
        self.project = project
        self.sequence = sequence
        self.assets = assets
        self.durations = durations
    }
}

public enum TemplateCompiler {
    static let narrationTemplates: Set<EditTemplateKind> = [
        .review,
        .tutorial,
        .interview
    ]

    public static func compile(
        plan: TemplatePlan,
        catalog: MediaCatalog,
        frameRate: RationalTime,
        sequenceName: String? = nil
    ) throws -> CompiledTemplate {
        let speechClips = try plan.speech
            .sorted { $0.destRange.start < $1.destRange.start }
            .map { try makeVisual($0, muted: $0.muted) }
        let overlayClips = try plan.overlays
            .sorted { $0.destRange.start < $1.destRange.start }
            .map { try makeVisual($0, muted: true) }
        guard !speechClips.isEmpty || !overlayClips.isEmpty || !plan.texts.isEmpty else {
            throw NarrativeError.emptyPlan
        }
        var tracks: [Track] = []
        tracks.append(contentsOf: try textTracks(plan.texts + plan.subtitles))
        if !overlayClips.isEmpty {
            tracks.append(
                try Track(kind: .video, name: "V2 · B-roll", clips: overlayClips)
            )
        }
        if !speechClips.isEmpty {
            tracks.append(
                try Track(
                    kind: .video,
                    name: narrationTemplates.contains(plan.template)
                        ? "V1 · 口播"
                        : "V1 · 画面",
                    clips: speechClips
                )
            )
        }
        if let music = try musicTrack(plan: plan, catalog: catalog) {
            tracks.append(music)
        }
        let markers = (plan.texts + plan.subtitles).map {
            Marker(time: $0.destRange.start, name: $0.role.rawValue)
        }
        let sequence = try Sequence(
            name: sequenceName ?? plan.title,
            tracks: tracks,
            markers: markers
        )
        let project = try Project(frameRate: frameRate, sequences: [sequence])
        return CompiledTemplate(
            plan: plan,
            project: project,
            sequence: sequence,
            assets: catalog.urls,
            durations: catalog.durations
        )
    }

    /// Text roles live on separate tracks: a title and a name card overlap in
    /// time by design, and a track may not contain overlapping clips.
    private static func textTracks(
        _ texts: [TemplateTextClip]
    ) throws -> [Track] {
        let order: [TemplateTextRole] = [
            .title,
            .nameCard,
            .chapter,
            .outro,
            .subtitle
        ]
        var tracks: [Track] = []
        for role in order {
            let clips = try texts
                .filter { $0.role == role && $0.entrance != .typewriter }
                .sorted { $0.destRange.start < $1.destRange.start }
                .map { try makeText($0) }
            guard !clips.isEmpty else { continue }
            tracks.append(
                try Track(
                    kind: .video,
                    name: "文字 · \(role.rawValue)",
                    clips: clips
                )
            )
        }
        for text in texts where text.entrance == .typewriter {
            tracks.append(contentsOf: try typewriterTracks(text))
        }
        return tracks
    }

    private static func makeVisual(
        _ source: TemplateClip,
        muted: Bool
    ) throws -> Clip {
        let isImage = source.kind == .image
        let sourceRange = isImage
            ? try TimeRange(start: .zero, end: source.destRange.duration)
            : source.sourceRange
        return try Clip(
            assetID: source.assetID,
            sourceKind: source.kind,
            sourceRange: sourceRange,
            destRange: source.destRange,
            audioMode: muted ? .muted : .embedded,
            transform: ClipTransform(scale: source.baseScale),
            animation: try animation(for: source)
        )
    }

    private static func makeText(_ source: TemplateTextClip) throws -> Clip {
        try makeTextClip(
            content: source.content,
            source: source,
            positionX: 0
        )
    }

    static func makeTextClip(
        content: String,
        source: TemplateTextClip,
        positionX: Double
    ) throws -> Clip {
        let isSubtitle = source.role == .subtitle
        let isNameCard = source.role == .nameCard
        let style = source.style
        // An explicit style with no background means "no box": fall back to
        // no color and zero opacity rather than the legacy subtitle bar.
        let backgroundColor: ClipColorRGB?
        let backgroundOpacity: Double
        if let style {
            backgroundColor = style.backgroundColor
            backgroundOpacity = style.backgroundColor == nil
                ? 0
                : style.backgroundOpacity
        } else {
            backgroundColor = isNameCard || isSubtitle ? .black : nil
            backgroundOpacity = isSubtitle ? 0.5 : 0.55
        }
        let text = try ClipText(
            content: content,
            fontName: style?.fontName ?? "PingFangSC-Semibold",
            fontSize: style?.fontSize ?? fontSize(for: source.role),
            color: style?.color ?? .white,
            alignment: style?.alignment ?? .center,
            strokeWidth: style?.strokeWidth
                ?? (isNameCard || isSubtitle ? 0 : 0.012),
            strokeColor: style?.strokeColor ?? .black,
            backgroundColor: backgroundColor,
            backgroundOpacity: backgroundOpacity
        )
        let animation = source.entrance == .typewriter
            ? try typewriterFade(duration: source.destRange.duration)
            : try textAnimation(for: source)
        return try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: text,
            sourceRange: try TimeRange(
                start: .zero,
                end: source.destRange.duration
            ),
            destRange: source.destRange,
            transform: ClipTransform(
                positionX: positionX,
                positionY: source.style?.positionY ?? source.positionY
            ),
            animation: animation
        )
    }

    static func fontSize(for role: TemplateTextRole) -> Double {
        switch role {
        case .title: 0.13
        case .nameCard: 0.055
        case .outro: 0.1
        case .chapter: 0.08
        case .subtitle: 0.048
        }
    }
}
