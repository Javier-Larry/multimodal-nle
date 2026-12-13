import EditTools
import Foundation
import TimelineCore

// Cue rewriting is separate from cue construction so the prompt-facing
// naming and the argument rewriting can be reviewed independently.
extension CueSheet {
    // MARK: - Rewriting

    public func resolve(tool: String, arguments: JSONValue) throws -> JSONValue {
        guard case let .object(fields) = arguments else {
            throw ToolError(.invalidArgument, "Arguments for \(tool) must be an object.")
        }
        var resolved: [String: JSONValue] = [:]
        for (key, value) in fields {
            resolved[key] = try resolveField(key, value: value)
        }
        return .object(resolved)
    }

    private func resolveField(_ field: String, value: JSONValue) throws -> JSONValue {
        switch field {
        case "asset_id":
            return .string(try identifier(value, kind: .asset, field: field))
        case "clip_id":
            return .string(try identifier(value, kind: .clip, field: field))
        case "track_id":
            return .string(try identifier(value, kind: .track, field: field))
        case "sequence_id":
            return .string(try sequenceIdentifier(value))
        case "range", "dest_range", "source_range":
            if let reference = cueReference(value) {
                return try rangeArgument(reference)
            }
            return try resolveNested(value)
        case "destination", "at", "to", "time":
            if let reference = cueReference(value) {
                return try rationalArgument(reference)
            }
            return try resolveNested(value)
        default:
            return try resolveNested(value)
        }
    }

    private func resolveNested(_ value: JSONValue) throws -> JSONValue {
        switch value {
        case let .object(fields):
            var resolved: [String: JSONValue] = [:]
            for (key, child) in fields {
                resolved[key] = try resolveField(key, value: child)
            }
            return .object(resolved)
        case let .array(items):
            return .array(try items.map(resolveNested))
        default:
            return value
        }
    }

    private struct CueReference {
        let cue: String
        let edge: String
    }

    private func cueReference(_ value: JSONValue) -> CueReference? {
        guard case let .object(fields) = value,
              case let .string(cue)? = fields["cue"]
        else {
            return nil
        }
        let edge: String
        if case let .string(raw)? = fields["edge"] {
            edge = raw
        } else {
            edge = "start"
        }
        return CueReference(cue: cue, edge: edge)
    }

    private func identifier(
        _ value: JSONValue,
        kind: Kind,
        field: String
    ) throws -> String {
        guard case let .string(raw) = value else {
            throw ToolError(.invalidArgument, "\(field) must be a string or a cue.")
        }
        if let entry = entries[raw] {
            guard entry.kind == kind else {
                throw ToolError(
                    .invalidArgument,
                    "Cue \(raw) is a \(entry.kind.rawValue), not a \(kind.rawValue)."
                )
            }
            return entry.identifier
        }
        if raw.contains("-"), UUID(uuidString: raw) != nil {
            return raw
        }
        throw ToolError(.invalidArgument, "Unknown cue \(raw) for \(field).")
    }

    private func sequenceIdentifier(_ value: JSONValue) throws -> String {
        guard case let .string(raw) = value else {
            throw ToolError(.invalidArgument, "sequence_id must be a string or seq.")
        }
        if raw == "seq" {
            return sequenceID.description
        }
        if UUID(uuidString: raw) != nil {
            return raw
        }
        throw ToolError(.invalidArgument, "Unknown sequence cue \(raw).")
    }

    private func rangeArgument(_ reference: CueReference) throws -> JSONValue {
        let entry = try entry(reference.cue)
        guard let start = entry.startSeconds, let end = entry.endSeconds else {
            throw ToolError(
                .invalidArgument,
                "Cue \(reference.cue) has no time range; use s*, c*, or au* clip cues."
            )
        }
        return .object([
            "start": try rationalJSON(start),
            "end": try rationalJSON(end)
        ])
    }

    private func rationalArgument(_ reference: CueReference) throws -> JSONValue {
        let entry = try entry(reference.cue)
        let seconds: Double
        switch reference.edge {
        case "start":
            guard let start = entry.startSeconds else {
                throw ToolError(.invalidArgument, "Cue \(reference.cue) has no start time.")
            }
            seconds = start
        case "end":
            guard let end = entry.endSeconds else {
                throw ToolError(.invalidArgument, "Cue \(reference.cue) has no end time.")
            }
            seconds = end
        default:
            throw ToolError(.invalidArgument, "edge must be \"start\" or \"end\".")
        }
        return try rationalJSON(seconds)
    }

    private func entry(_ cue: String) throws -> Entry {
        guard let entry = entries[cue] else {
            throw ToolError(.invalidArgument, "Unknown cue \(cue).")
        }
        return entry
    }

    private func rationalJSON(_ seconds: Double) throws -> JSONValue {
        let fps = Double(frameRate.num) / Double(frameRate.den)
        guard fps > 0, seconds.isFinite else {
            throw ToolError(.invalidArgument, "Cannot map \(seconds)s to frames.")
        }
        let frames = Int64((seconds * fps).rounded())
        guard let time = try? RationalTime(
            num: frames * frameRate.den,
            den: frameRate.num
        ) else {
            throw ToolError(.invalidArgument, "Cannot represent \(seconds)s at this frame rate.")
        }
        return .object([
            "num": .integer(time.num),
            "den": .integer(time.den)
        ])
    }
}
