import EditTools
import Foundation
import TimelineCore

/// Scope rules for Only Cut mode. The prompt tells the model the target; the
/// same rules are enforced in Swift before a tool plan can reach the engine.
enum OnlyCutScope {
    struct Target {
        let sequence: Sequence
        let track: Track
        let clip: Clip
    }

    static func target(
        clipID: ClipID?,
        sequenceID: SequenceID,
        in project: Project
    ) -> Target? {
        guard let clipID,
              let sequence = project.sequences.first(where: { $0.id == sequenceID }),
              let track = sequence.tracks.first(where: { track in
                  track.clips.contains { $0.id == clipID }
              }),
              let clip = track.clips.first(where: { $0.id == clipID }) else {
            return nil
        }
        return Target(sequence: sequence, track: track, clip: clip)
    }

    // swiftlint:disable:next cyclomatic_complexity
    static func clipID(of invocation: ToolInvocation) -> ClipID? {
        switch invocation {
        case .getTimeline, .insertClip, .overwriteClip, .rippleDelete, .splitClip,
            .insertStillClip, .insertTextClip, .addMarker, .removeMarker, .addTrack,
            .removeTrack, .updateTrack:
            nil
        case let .trimClip(args):
            args.clipID
        case let .slideClip(args):
            args.clipID
        case let .slipClip(args):
            args.clipID
        case let .setClipTransform(args):
            args.clipID
        case let .setClipBlendMode(args):
            args.clipID
        case let .setClipTransition(args):
            args.clipID
        case let .setClipSpeed(args):
            args.clipID
        case let .setClipAnimation(args):
            args.clipID
        case let .setClipAudio(args):
            args.clipID
        case let .setClipColor(args):
            args.clipID
        case let .setClipLUT(args):
            args.clipID
        case let .setClipChromaKey(args):
            args.clipID
        case let .setClipMasks(args):
            args.clipID
        case let .setClipText(args):
            args.clipID
        case let .setClipColorCurves(args):
            args.clipID
        case let .setClipMaskKeyframes(args):
            args.clipID
        case let .setClipSecondaryGrade(args):
            args.clipID
        case let .setClipEffects(args):
            args.clipID
        }
    }

    static func summary(_ target: Target) -> String {
        let start = EditTime.seconds(target.clip.destRange.start)
        let end = EditTime.seconds(target.clip.destRange.end)
        return String(
            format: "clip %@ on track \"%@\" (%0.2fs–%0.2fs)",
            target.clip.id.description,
            target.track.name.isEmpty ? "untitled" : target.track.name,
            start,
            end
        )
    }
}
