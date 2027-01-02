import Foundation
import TimelineCore

extension ToolEngine {
    func performEffect(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case .setClipTransform, .setClipBlendMode, .setClipTransition,
            .setClipSpeed:
            return try performLook(invocation, on: project)
        default:
            return try performGrade(invocation, on: project)
        }
    }

    private func performLook(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case let .setClipTransform(args):
            return try setTransform(args, in: project)
        case let .setClipBlendMode(args):
            return try setBlendMode(args, in: project)
        case let .setClipTransition(args):
            return try setTransition(args, in: project)
        case let .setClipSpeed(args):
            return try setSpeed(args, in: project)
        default:
            throw ToolError(.internalError, "Look invocation routed incorrectly.")
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func performGrade(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case let .setClipAnimation(args):
            return try setAnimation(args, in: project)
        case let .setClipAudio(args):
            return try setAudio(args, in: project)
        case let .setClipColor(args):
            return try setColor(args, in: project)
        case let .setClipLUT(args):
            return try setLUT(args, in: project)
        case let .setClipChromaKey(args):
            return try setChromaKey(args, in: project)
        case let .setClipMasks(args):
            return try setMasks(args, in: project)
        case let .setClipColorCurves(args):
            return try setColorCurves(args, in: project)
        case let .setClipMaskKeyframes(args):
            return try setMaskKeyframes(args, in: project)
        case let .setClipSecondaryGrade(args):
            return try setSecondaryGrade(args, in: project)
        case let .setClipEffects(args):
            return try setEffects(args, in: project)
        default:
            throw ToolError(.internalError, "Grade invocation routed incorrectly.")
        }
    }

    private func existingClip(
        _ clipID: ClipID,
        in project: Project
    ) throws -> Clip {
        for sequence in project.sequences {
            for track in sequence.tracks {
                if let clip = track.clips.first(where: { $0.id == clipID }) {
                    return clip
                }
            }
        }
        throw ToolError(.notFound, "Clip \(clipID) not found.")
    }

    private func setTransform(
        _ args: SetClipTransformArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        guard args.transform.hasChange else {
            throw ToolError(
                .invalidArgument,
                "transform must contain at least one field."
            )
        }
        let clip = try existingClip(args.clipID, in: project)
        let updated = try project.settingClipTransform(
            args.clipID,
            transform: try args.transform.applying(to: clip.transform)
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setBlendMode(
        _ args: SetClipBlendModeArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let updated = try project.settingClipBlendMode(
            args.clipID,
            blendMode: args.blendMode
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setTransition(
        _ args: SetClipTransitionArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let transition = try args.transition?.model()
        let updated = try project.settingClipTransition(
            args.clipID,
            transition: transition
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setSpeed(
        _ args: SetClipSpeedArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let updated = try project.settingClipSpeed(
            args.clipID,
            to: args.speed
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setAnimation(
        _ args: SetClipAnimationArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let animation = try args.animation?.model()
        let updated = try project.settingClipAnimation(
            args.clipID,
            animation: animation
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setAudio(
        _ args: SetClipAudioArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        guard args.audio.hasChange else {
            throw ToolError(
                .invalidArgument,
                "audio must contain at least one field."
            )
        }
        let clip = try existingClip(args.clipID, in: project)
        let audio = try args.audio.applying(to: clip.audio)
        let updated = try project.settingClipAudio(
            args.clipID,
            audio: audio
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setColor(
        _ args: SetClipColorArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        guard args.color.hasChange else {
            throw ToolError(
                .invalidArgument,
                "color must contain at least one field."
            )
        }
        let clip = try existingClip(args.clipID, in: project)
        let color = try args.color.applying(to: clip.color)
        let updated = try project.settingClipColor(args.clipID, color: color)
        return (updated, clipPayload([args.clipID]))
    }

    private func setLUT(
        _ args: SetClipLUTArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let lut = try args.lut?.model()
        let updated = try project.settingClipLUT(args.clipID, lut: lut)
        return (updated, clipPayload([args.clipID]))
    }

    private func setChromaKey(
        _ args: SetClipChromaKeyArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let key = try args.chromaKey?.model()
        let updated = try project.settingClipChromaKey(
            args.clipID,
            chromaKey: key
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setMasks(
        _ args: SetClipMasksArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let masks = try args.masks.map { try $0.model() }
        let updated = try project.settingClipMasks(
            args.clipID,
            masks: masks
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setColorCurves(
        _ args: SetClipColorCurvesArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let clip = try existingClip(args.clipID, in: project)
        let curves = try args.curves.applying(to: clip.color.curves)
        let color = try ClipColorGrade(
            exposure: clip.color.exposure,
            contrast: clip.color.contrast,
            saturation: clip.color.saturation,
            temperature: clip.color.temperature,
            tint: clip.color.tint,
            lift: clip.color.lift,
            gamma: clip.color.gamma,
            gain: clip.color.gain,
            curves: curves
        )
        let updated = try project.settingClipColor(args.clipID, color: color)
        return (updated, clipPayload([args.clipID]))
    }

    private func setMaskKeyframes(
        _ args: SetClipMaskKeyframesArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let keyframes = try args.keyframes.map { try $0.model() }
        let updated = try project.settingClipMaskKeyframes(
            args.clipID,
            maskID: args.maskID,
            keyframes: keyframes
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setSecondaryGrade(
        _ args: SetClipSecondaryGradeArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        _ = try existingClip(args.clipID, in: project)
        let secondary = try args.secondaryGrade?.model()
        let updated = try project.settingClipSecondaryGrade(
            args.clipID,
            secondaryGrade: secondary
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func setEffects(
        _ args: SetClipEffectsArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let clip = try existingClip(args.clipID, in: project)
        let patches = try args.effects.map { try $0.model() }
        let effects = (args.append ?? false) ? clip.effects + patches : patches
        let updated = try project.settingClipEffects(args.clipID, effects: effects)
        return (updated, clipPayload([args.clipID]))
    }
}
