import EditTools
import Foundation
import TimelineCore

/// A compiled narrative cut: speech on V1, contextual B-roll on V2.
public struct CompiledNarrative: Sendable {
    public let plan: NarrativePlan
    public let project: Project
    public let sequence: Sequence
    public let assets: [AssetID: URL]
    public let durations: [AssetID: RationalTime]

    public init(
        plan: NarrativePlan,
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

public enum NarrativeCompiler {
    public static func compile(
        plan: NarrativePlan,
        catalog: MediaCatalog,
        frameRate: RationalTime,
        sequenceName: String? = nil
    ) throws -> CompiledNarrative {
        let speechClips = try plan.speech.map {
            try makeClip($0, muted: false)
        }
        guard !speechClips.isEmpty else {
            throw NarrativeError.emptyPlan
        }
        let overlayClips = try plan.overlays.map {
            try makeClip($0, muted: true)
        }
        var tracks: [Track] = []
        if !overlayClips.isEmpty {
            tracks.append(
                try Track(kind: .video, name: "V2 · B-roll", clips: overlayClips)
            )
        }
        tracks.append(
            try Track(kind: .video, name: "V1 · 口播", clips: speechClips)
        )
        let markers = plan.overlays.map {
            Marker(time: $0.destRange.start, name: "B-roll")
        }
        let sequence = try Sequence(
            name: sequenceName ?? plan.title,
            tracks: tracks,
            markers: markers
        )
        let project = try Project(frameRate: frameRate, sequences: [sequence])
        guard sequence.duration > .zero else {
            throw NarrativeError.emptyPlan
        }
        return CompiledNarrative(
            plan: plan,
            project: project,
            sequence: sequence,
            assets: catalog.urls,
            durations: catalog.durations
        )
    }

    private static func makeClip(
        _ source: NarrativeClip,
        muted: Bool
    ) throws -> Clip {
        try Clip(
            assetID: source.assetID,
            sourceRange: source.sourceRange,
            destRange: source.destRange,
            audioMode: muted ? .muted : .embedded
        )
    }
}
