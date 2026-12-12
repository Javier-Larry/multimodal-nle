import Foundation
import TimelineCore

extension ToolEngine {
    func performStill(
        _ invocation: ToolInvocation,
        on project: Project
    ) throws -> (Project, JSONValue) {
        switch invocation {
        case let .insertStillClip(args):
            return try insertStill(args, into: project)
        case let .insertTextClip(args):
            return try insertText(args, into: project)
        case let .setClipText(args):
            return try setText(args, in: project)
        default:
            throw ToolError(.internalError, "Still invocation routed incorrectly.")
        }
    }

    private func insertStill(
        _ args: InsertStillClipArgs,
        into project: Project
    ) throws -> (Project, JSONValue) {
        let id = args.clipID ?? ClipID()
        let duration = args.duration ?? defaultStillDuration
        let updated = try project.insertingClip(
            assetID: args.assetID,
            sourceRange: try TimeRange(start: .zero, end: duration),
            at: args.destination,
            in: args.sequenceID,
            track: args.trackID,
            id: id,
            sourceKind: .image
        )
        return (updated, clipPayload([id]))
    }

    private func insertText(
        _ args: InsertTextClipArgs,
        into project: Project
    ) throws -> (Project, JSONValue) {
        let id = args.clipID ?? ClipID()
        let duration = args.duration ?? defaultStillDuration
        let text = try args.text.model()
        let updated = try project.insertingClip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: .zero, end: duration),
            at: args.destination,
            in: args.sequenceID,
            track: args.trackID,
            id: id,
            sourceKind: .text,
            text: text
        )
        return (updated, clipPayload([id]))
    }

    private func setText(
        _ args: SetClipTextArgs,
        in project: Project
    ) throws -> (Project, JSONValue) {
        let text = try args.text.model()
        let updated = try project.settingClipText(args.clipID, text: text)
        return (updated, clipPayload([args.clipID]))
    }

    private var defaultStillDuration: RationalTime {
        (try? RationalTime(num: 3, den: 1)) ?? .zero
    }
}
