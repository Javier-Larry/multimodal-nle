import Foundation
import TimelineCore

extension ToolEngine {
    func perform(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case let .getTimeline(args):
            return (project, try timelinePayload(args, project: project))
        case .insertClip, .overwriteClip, .rippleDelete, .trimClip, .splitClip, .slideClip,
            .slipClip:
            return try performClip(invocation, on: project)
        case .addMarker, .removeMarker, .addTrack, .removeTrack, .updateTrack:
            return try performDocument(invocation, on: project)
        case .setClipTransform, .setClipBlendMode, .setClipTransition,
            .setClipSpeed, .setClipAnimation, .setClipAudio, .setClipColor,
            .setClipLUT, .setClipChromaKey, .setClipMasks,
            .setClipColorCurves, .setClipMaskKeyframes, .setClipSecondaryGrade,
            .setClipEffects:
            return try performEffect(invocation, on: project)
        case .insertStillClip, .insertTextClip, .setClipText:
            return try performStill(invocation, on: project)
        }
    }

    private func performClip(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case let .insertClip(args):
            return try insert(args, into: project)
        case let .overwriteClip(args):
            return try overwrite(args, in: project)
        case let .rippleDelete(args):
            return try rippleDelete(args, in: project)
        case let .trimClip(args):
            return try trim(args, in: project)
        case let .splitClip(args):
            return try split(args, in: project)
        case let .slideClip(args):
            return try slide(args, in: project)
        case let .slipClip(args):
            return try slip(args, in: project)
        default:
            throw ToolError(.internalError, "Clip invocation routed incorrectly.")
        }
    }

    private func performDocument(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case let .addMarker(args):
            return try addMarker(args, to: project)
        case let .removeMarker(args):
            return try removeMarker(args, from: project)
        case let .addTrack(args):
            return try addTrack(args, to: project)
        case let .removeTrack(args):
            return try removeTrack(args, from: project)
        case let .updateTrack(args):
            return try updateTrack(args, in: project)
        default:
            throw ToolError(.internalError, "Document invocation routed incorrectly.")
        }
    }

    private func insert(
        _ args: InsertClipArgs,
        into project: Project
    ) throws -> (Project, JSONValue) {
        let id = args.clipID ?? ClipID()
        let updated = try project.insertingClip(
            assetID: args.assetID,
            sourceRange: args.sourceRange,
            at: args.destination,
            in: args.sequenceID,
            track: args.trackID,
            id: id
        )
        return (updated, clipPayload([id]))
    }

    private func overwrite(
        _ args: OverwriteClipArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let id = args.clipID ?? ClipID()
        let updated = try project.overwritingClip(
            assetID: args.assetID,
            sourceRange: args.sourceRange,
            destRange: args.destRange,
            in: args.sequenceID,
            track: args.trackID,
            id: id
        )
        return (updated, clipPayload([id]))
    }

    private func rippleDelete(
        _ args: RippleDeleteArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.rippleDeletingRange(
            args.range,
            in: args.sequenceID,
            track: args.trackID
        )
        return (updated, .object([:]))
    }

    private func trim(
        _ args: TrimClipArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.trimmingClip(
            args.clipID,
            sourceRange: args.sourceRange,
            destRange: args.destRange
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func split(
        _ args: SplitClipArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let before = Set(allClipIDs(in: project))
        let updated = try project.splittingClip(args.clipID, at: args.splitTime)
        let created = allClipIDs(in: updated).filter { !before.contains($0) }
        return (updated, clipPayload(created))
    }

    private func slide(
        _ args: SlideClipArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.slidingClip(
            args.clipID,
            to: args.destination
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func slip(
        _ args: SlipClipArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.slippingClip(
            args.clipID,
            by: args.delta,
            within: args.assetRange
        )
        return (updated, clipPayload([args.clipID]))
    }

    private func addMarker(
        _ args: AddMarkerArgs,
        to project: Project
    ) throws -> (Project, JSONValue) {
        let marker = Marker(
            time: args.time,
            name: args.name ?? "",
            color: args.color ?? .orange
        )
        let updated = try project.addingMarker(marker, to: args.sequenceID)
        return (
            updated,
            .object(["marker_id": .string(marker.id.description)])
        )
    }

    private func removeMarker(
        _ args: RemoveMarkerArgs,
        from project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.removingMarker(
            args.markerID,
            from: args.sequenceID
        )
        return (
            updated,
            .object(["marker_id": .string(args.markerID.description)])
        )
    }

    private func addTrack(
        _ args: AddTrackArgs,
        to project: Project
    ) throws -> (Project, JSONValue) {
        let before = Set(allTrackIDs(in: project))
        let updated = try project.addingTrack(
            kind: args.kind,
            name: args.name ?? "",
            in: args.sequenceID
        )
        let created = allTrackIDs(in: updated).filter { !before.contains($0) }
        guard let trackID = created.first else {
            throw ToolError(.internalError, "Track was created without an ID.")
        }
        return (updated, .object(["track_id": .string(trackID.description)]))
    }

    private func removeTrack(
        _ args: RemoveTrackArgs,
        from project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.removingTrack(
            args.trackID,
            in: args.sequenceID
        )
        return (
            updated,
            .object(["track_id": .string(args.trackID.description)])
        )
    }

    private func updateTrack(
        _ args: UpdateTrackArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let updated = try project.updatingTrack(
            args.trackID,
            in: args.sequenceID,
            name: args.name,
            isMuted: args.isMuted,
            isHidden: args.isHidden,
            isLocked: args.isLocked
        )
        return (
            updated,
            .object(["track_id": .string(args.trackID.description)])
        )
    }

    func clipPayload(_ ids: [ClipID]) -> JSONValue {
        .object([
            "clip_ids": .array(ids.map { .string($0.description) })
        ])
    }

    private func allClipIDs(in project: Project) -> [ClipID] {
        project.sequences.flatMap(\.tracks).flatMap(\.clips).map(\.id)
    }

    private func allTrackIDs(in project: Project) -> [TrackID] {
        project.sequences.flatMap(\.tracks).map(\.id)
    }

    func toolError(from error: any Error) -> ToolError {
        if let toolError = error as? ToolError {
            return toolError
        }

        if let modelError = error as? TimelineModelError {
            return ToolError(.invalidArgument, "Invalid value: \(modelError)")
        }
        guard let editError = error as? TimelineEditError else {
            return ToolError(.internalError, "Unexpected failure: \(error)")
        }
        if let notFound = notFoundError(editError) {
            return notFound
        }
        return stateError(editError)
    }

    private func notFoundError(_ error: TimelineEditError) -> ToolError? {
        switch error {
        case let .clipNotFound(id):
            return ToolError(.notFound, "Clip \(id) not found.")
        case let .sequenceNotFound(id):
            return ToolError(.notFound, "Sequence \(id) not found.")
        case let .trackNotFound(id):
            return ToolError(.notFound, "Track \(id) not found.")
        case let .markerNotFound(id):
            return ToolError(.notFound, "Marker \(id) not found.")
        default:
            return nil
        }
    }

    private func stateError(_ error: TimelineEditError) -> ToolError {
        switch error {
        case .emptyRange:
            return ToolError(.invalidArgument, "The range must not be empty.")
        case let .invalidSplitPoint(id):
            return ToolError(
                .invariantViolation,
                "Split point must be strictly inside clip \(id)."
            )
        case .sourceRangeOutsideAsset:
            return ToolError(
                .invariantViolation,
                "Slip would move the source window outside the asset."
            )
        case let .trackLocked(id):
            return ToolError(.invariantViolation, "Track \(id) is locked.")
        case let .trackNotEmpty(id):
            return ToolError(
                .invariantViolation,
                "Track \(id) still has clips; remove them first."
            )
        case let .invalidClip(modelError):
            return ToolError(.invariantViolation, "Model invariant failed: \(modelError)")
        case .arithmeticOverflow:
            return ToolError(.internalError, "Time arithmetic overflowed.")
        default:
            return ToolError(.internalError, "Unhandled edit failure: \(error)")
        }
    }
}
