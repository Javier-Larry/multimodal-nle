import EditTools
import Foundation
import TimelineCore

/// A plan compiled into a validated project. The project is a value, so
/// candidates can be built, scored, and thrown away without touching the
/// document the user is editing.
public struct CompiledEdit: Sendable {
    public let plan: EditPlan
    public let project: Project
    public let sequence: Sequence
    public let assets: [AssetID: URL]
    public let durations: [AssetID: RationalTime]

    public init(
        plan: EditPlan,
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

/// Turns an `EditPlan` into a fresh, fully validated `Project`.
///
/// The compiler is the deterministic execution step: the planner only picks
/// media, in-points, and durations. Every clip duration is checked against the
/// real asset duration before the editor ever renders a frame.
public enum EditPlanCompiler {
    public static func compile(
        plan: EditPlan,
        catalog: MediaCatalog,
        frameRate: RationalTime,
        sequenceName: String? = nil
    ) throws -> CompiledEdit {
        let videoTrack = try makeVideoTrack(plan: plan, catalog: catalog)
        var tracks: [Track] = [videoTrack]
        if let musicTrack = try makeMusicTrack(plan: plan, catalog: catalog) {
            tracks.append(musicTrack)
        }
        let markers = plan.cutTimes.map {
            Marker(time: $0, name: "切点")
        }
        let sequence = try Sequence(
            name: sequenceName ?? plan.name,
            tracks: tracks,
            markers: markers
        )
        let project = try Project(frameRate: frameRate, sequences: [sequence])
        return CompiledEdit(
            plan: plan,
            project: project,
            sequence: sequence,
            assets: catalog.urls,
            durations: catalog.durations
        )
    }

    private static func makeVideoTrack(
        plan: EditPlan,
        catalog: MediaCatalog
    ) throws -> Track {
        var clips: [Clip] = []
        var cursor = RationalTime.zero
        for shot in plan.shots {
            guard let asset = catalog.asset(shot.assetID) else {
                throw EditPlanError.unknownAsset(shot.assetID)
            }
            let sourceEnd: RationalTime
            do {
                sourceEnd = try shot.sourceIn + shot.duration
            } catch {
                throw EditPlanError.invalidShot(clips.count)
            }
            guard shot.duration > .zero,
                  shot.sourceIn >= .zero,
                  sourceEnd <= asset.duration else {
                throw EditPlanError.sourceOutOfRange(shot.assetID)
            }
            let sourceRange: TimeRange
            let destRange: TimeRange
            do {
                sourceRange = try TimeRange(start: shot.sourceIn, end: sourceEnd)
                destRange = try TimeRange(
                    start: cursor,
                    end: cursor + shot.duration
                )
            } catch {
                throw EditPlanError.invalidShot(clips.count)
            }
            // Montage audio comes from the music bed, not from random source
            // sound. Muting here is explicit and undoable per clip.
            clips.append(
                try Clip(
                    assetID: shot.assetID,
                    sourceRange: sourceRange,
                    destRange: destRange,
                    audioMode: .muted
                )
            )
            cursor = destRange.end
        }
        guard cursor == plan.targetDuration else {
            throw EditPlanError.durationMismatch
        }
        return try Track(kind: .video, name: "V1", clips: clips)
    }

    private static func makeMusicTrack(
        plan: EditPlan,
        catalog: MediaCatalog
    ) throws -> Track? {
        guard let music = plan.music else { return nil }
        guard let musicAsset = catalog.asset(music.assetID) else {
            throw EditPlanError.unknownAsset(music.assetID)
        }
        let sourceEnd: RationalTime
        do {
            sourceEnd = try music.sourceIn + music.duration
        } catch {
            throw EditPlanError.musicTooShort
        }
        guard sourceEnd <= musicAsset.duration else {
            throw EditPlanError.musicTooShort
        }
        let sourceRange = try TimeRange(start: music.sourceIn, end: sourceEnd)
        let destRange = try TimeRange(start: .zero, end: music.duration)
        let settings = try ClipAudioSettings(
            gain: music.gain,
            fadeIn: .zero,
            fadeOut: .zero
        )
        let musicClip = try Clip(
            assetID: music.assetID,
            sourceRange: sourceRange,
            destRange: destRange,
            audio: settings
        )
        return try Track(kind: .audio, name: "A1", clips: [musicClip])
    }

}
