// swiftlint:disable file_length type_body_length function_body_length cyclomatic_complexity
import Foundation
import TimelineCore

public struct OTIOImportResult: Sendable {
    public let project: Project
    public let sequenceID: SequenceID
    public let assetPaths: [AssetID: String]
    public let warnings: [String]

    public init(
        project: Project,
        sequenceID: SequenceID,
        assetPaths: [AssetID: String],
        warnings: [String]
    ) {
        self.project = project
        self.sequenceID = sequenceID
        self.assetPaths = assetPaths
        self.warnings = warnings
    }
}

/// Reads OTIO JSON into an L1 project.
///
/// Clips written by `OTIOExporter` carry their exact L1 JSON in metadata and
/// round-trip losslessly. Foreign OTIO files are read structurally: tracks,
/// gaps, clips, external references, speed warps, markers, and nested stacks,
/// with unsupported effects reported as warnings instead of guessed at.
public enum OTIOImporter {
    public static func decode(_ data: Data) throws -> OTIOImportResult {
        guard let root = try? JSONSerialization.jsonObject(with: data),
              let rootDictionary = root as? [String: Any]
        else {
            throw OTIOError.invalidJSON
        }
        let timeline = try timelineDictionary(from: rootDictionary)
        var context = ParseContext()
        let frameRate = context.projectFrameRate(from: timeline)
        let timelineMeta = metadata(timeline)

        let sequenceID: SequenceID
        if let raw = timelineMeta["sequenceID"] as? String,
           let uuid = UUID(uuidString: raw) {
            sequenceID = SequenceID(rawValue: uuid)
        } else {
            sequenceID = SequenceID()
        }
        let sequenceFrameRate = context.rational(from: timelineMeta["sequenceFrameRate"])
        guard let stack = timeline["tracks"] as? [String: Any] else {
            throw OTIOError.invalidDocument("timeline has no tracks stack")
        }
        let markers = context.markers(
            from: stack["markers"],
            defaultColor: .orange
        )
        let tracks = try context.tracks(from: stack["children"], onVideoTrack: false)
        let name = OTIOJSON.string(timeline["name"]) ?? "Imported Timeline"
        let rootSequence: Sequence
        do {
            rootSequence = try Sequence(
                id: sequenceID,
                name: name,
                frameRate: sequenceFrameRate,
                tracks: tracks,
                markers: markers
            )
        } catch {
            throw OTIOError.invalidModel("root sequence: \(error)")
        }
        var sequences = [rootSequence]
        sequences.append(contentsOf: context.childSequences.values.filter { $0.id != sequenceID })
        if let order = timelineMeta["sequenceOrder"] as? [String] {
            let rank = Dictionary(
                uniqueKeysWithValues: order.enumerated().map { ($1, $0) }
            )
            sequences.sort { lhs, rhs in
                let left = rank[lhs.id.description] ?? Int.max
                let right = rank[rhs.id.description] ?? Int.max
                if left != right {
                    return left < right
                }
                return lhs.id.description < rhs.id.description
            }
        }
        let project: Project
        do {
            project = try Project(
                frameRate: frameRate,
                sequences: sequences
            )
        } catch {
            throw OTIOError.invalidModel("project: \(error)")
        }
        return OTIOImportResult(
            project: project,
            sequenceID: sequenceID,
            assetPaths: context.assetPathsByID,
            warnings: context.warnings
        )
    }

    private static func timelineDictionary(
        from root: [String: Any]
    ) throws -> [String: Any] {
        let schema = OTIOJSON.string(root["OTIO_SCHEMA"]) ?? ""
        if schema.hasPrefix("Timeline.") {
            return root
        }
        if schema.hasPrefix("SerializableCollection."),
           let children = root["children"] as? [[String: Any]],
           let timeline = children.first(where: {
               (OTIOJSON.string($0["OTIO_SCHEMA"]) ?? "").hasPrefix("Timeline.")
           }) {
            return timeline
        }
        throw OTIOError.unsupportedSchema(schema)
    }

    private static func metadata(_ object: [String: Any]) -> [String: Any] {
        guard
            let metadata = object["metadata"] as? [String: Any],
            let mnle = metadata["mnle"] as? [String: Any]
        else {
            return [:]
        }
        return mnle
    }
}

private struct ParseContext {
    var assetPathsByID: [AssetID: String] = [:]
    private var assetIDsByPath: [String: AssetID] = [:]
    var childSequences: [SequenceID: Sequence] = [:]
    var warnings: [String] = []

    mutating func registerAssetPath(_ path: String, for id: AssetID) {
        assetPathsByID[id] = path
        assetIDsByPath[path] = id
    }

    mutating func assetID(forPath path: String) -> AssetID {
        if let existing = assetIDsByPath[path] {
            return existing
        }
        let id = AssetID()
        assetIDsByPath[path] = id
        assetPathsByID[id] = path
        return id
    }

    mutating func projectFrameRate(from timeline: [String: Any]) -> RationalTime {
        if let rate = rational(from: Self.metadata(timeline)["projectFrameRate"]) {
            return rate
        }
        if let start = timeline["global_start_time"] as? [String: Any],
           let rate = OTIOJSON.number(start["rate"]), rate > 0 {
            return Self.fps(rate)
        }
        return (try? RationalTime(num: 30, den: 1)) ?? .zero
    }

    func rational(from object: Any?) -> RationalTime? {
        guard let dictionary = object as? [String: Any],
              let num = OTIOJSON.number(dictionary["num"]),
              let den = OTIOJSON.number(dictionary["den"]),
              den > 0
        else {
            return nil
        }
        return try? RationalTime(num: Int64(num), den: Int64(den))
    }

    static func fps(_ rate: Double) -> RationalTime {
        if rate.rounded() == rate {
            return (try? RationalTime(num: Int64(rate), den: 1)) ?? .zero
        }
        return (try? RationalTime(num: Int64((rate * 1000).rounded()), den: 1000)) ?? .zero
    }

    func markers(from object: Any?, defaultColor: MarkerColor) -> [Marker] {
        guard let dictionaries = object as? [[String: Any]] else {
            return []
        }
        return dictionaries.compactMap { dictionary in
            guard let rangeObject = dictionary["marked_range"],
                  let range = try? OTIOJSON.range(from: rangeObject)
            else {
                return nil
            }
            let meta = Self.metadata(dictionary)
            let id: MarkerID
            if let raw = meta["id"] as? String, let uuid = UUID(uuidString: raw) {
                id = MarkerID(rawValue: uuid)
            } else {
                id = MarkerID()
            }
            let colorName = (meta["color"] as? String)
                ?? (OTIOJSON.string(dictionary["color"])?.lowercased())
            let color = colorName.flatMap { MarkerColor(rawValue: $0) }
                ?? Self.markerColor(fromOTIO: OTIOJSON.string(dictionary["color"]))
                ?? defaultColor
            return Marker(
                id: id,
                time: range.start,
                name: OTIOJSON.string(dictionary["name"]) ?? "",
                color: color
            )
        }
    }

    static func markerColor(fromOTIO value: String?) -> MarkerColor? {
        switch value?.uppercased() {
        case "BLUE": .blue
        case "GREEN": .green
        case "ORANGE", "YELLOW": .orange
        case "RED", "PINK", "MAGENTA": .red
        case "PURPLE", "CYAN": .purple
        default: nil
        }
    }

    static func metadata(_ object: [String: Any]) -> [String: Any] {
        guard
            let metadata = object["metadata"] as? [String: Any],
            let mnle = metadata["mnle"] as? [String: Any]
        else {
            return [:]
        }
        return mnle
    }

    mutating func tracks(
        from object: Any?,
        onVideoTrack: Bool
    ) throws -> [Track] {
        guard let dictionaries = object as? [[String: Any]] else {
            return []
        }
        var parsed: [(index: Int?, track: Track)] = []
        for dictionary in dictionaries {
            parsed.append(try parseTrack(dictionary, onVideoTrack: onVideoTrack))
        }
        if parsed.allSatisfy({ $0.index != nil }) {
            parsed.sort { ($0.index ?? 0) < ($1.index ?? 0) }
        } else if !parsed.isEmpty {
            // Foreign OTIO stacks list bottom-to-top; L1 lists top-first for
            // video and keeps audio tracks in append order.
            parsed.reverse()
        }
        return parsed.map(\.track)
    }

    private mutating func parseTrack(
        _ dictionary: [String: Any],
        onVideoTrack: Bool
    ) throws -> (index: Int?, track: Track) {
        let meta = Self.metadata(dictionary)
        let trackID: TrackID
        if let raw = meta["id"] as? String, let uuid = UUID(uuidString: raw) {
            trackID = TrackID(rawValue: uuid)
        } else {
            trackID = TrackID()
        }
        let kindString = (OTIOJSON.string(dictionary["kind"]) ?? "Video").lowercased()
        let kind: TrackKind = kindString.contains("audio") ? .audio : .video
        let index = (meta["trackIndex"] as? NSNumber)?.intValue
        let isMuted = OTIOJSON.bool(meta["isMuted"], default: false)
        let isHidden = OTIOJSON.bool(meta["isHidden"], default: false)
        let isLocked = OTIOJSON.bool(meta["isLocked"], default: false)

        var clips: [Clip] = []
        var cursor = RationalTime.zero
        guard let children = dictionary["children"] as? [[String: Any]] else {
            let empty = try Track(
                id: trackID,
                kind: kind,
                name: OTIOJSON.string(dictionary["name"]) ?? "",
                isMuted: isMuted,
                isHidden: isHidden,
                isLocked: isLocked,
                clips: []
            )
            return (index, empty)
        }
        for child in children {
            let schema = OTIOJSON.string(child["OTIO_SCHEMA"]) ?? ""
            if schema.hasPrefix("Gap.") {
                if let rangeObject = child["source_range"],
                   let range = try? OTIOJSON.range(from: rangeObject),
                   let next = try? cursor + range.duration {
                    cursor = next
                }
                continue
            }
            if schema.hasPrefix("Transition.") {
                warnings.append("OTIO transition skipped (not representable as a clip field yet)")
                continue
            }
            if schema.hasPrefix("Clip.") {
                let clip = try parseClip(child, cursor: cursor)
                clips.append(clip)
                cursor = clip.destRange.end
                continue
            }
            if schema.hasPrefix("Stack.") {
                let clip = try parseStackItem(child, cursor: cursor)
                clips.append(clip)
                cursor = clip.destRange.end
                continue
            }
            warnings.append("unsupported OTIO item \(schema) skipped")
        }
        do {
            let track = try Track(
                id: trackID,
                kind: kind,
                name: OTIOJSON.string(dictionary["name"]) ?? "",
                isMuted: isMuted,
                isHidden: isHidden,
                isLocked: isLocked,
                clips: clips
            )
            _ = onVideoTrack
            return (index, track)
        } catch {
            throw OTIOError.invalidModel("track: \(error)")
        }
    }

    private mutating func parseClip(
        _ dictionary: [String: Any],
        cursor: RationalTime
    ) throws -> Clip {
        let meta = Self.metadata(dictionary)
        if let embedded = meta["clip"], embedded is [String: Any] {
            let clip = try OTIOJSON.decodeClip(from: embedded)
            if clip.destRange.start != cursor {
                warnings.append("embedded clip destination did not match its track position")
            }
            let reference = mediaReference(dictionary)
            if let target = OTIOJSON.string(reference?["target_url"]), !target.isEmpty {
                let path = URL(string: target)?.path ?? target
                registerAssetPath(path, for: clip.assetID)
            }
            return clip
        }
        let sourceRange: TimeRange
        if let rangeObject = dictionary["source_range"] {
            sourceRange = try OTIOJSON.range(from: rangeObject)
        } else {
            // A missing source_range in OTIO means the clip uses the full
            // available range of its media; fall back to its reference range.
            let reference = mediaReference(dictionary)
            if let available = reference?["available_range"],
               let range = try? OTIOJSON.range(from: available) {
                sourceRange = range
            } else {
                throw OTIOError.invalidDocument("clip without source_range")
            }
        }
        let scalar = timeScalar(dictionary)
        let speed: ClipSpeed
        if abs(scalar - 1) < 1e-9 {
            speed = .normal
        } else {
            let numerator = Int64((scalar * 10_000).rounded())
            guard numerator > 0,
                  let parsed = try? ClipSpeed(num: numerator, den: 10_000)
            else {
                throw OTIOError.invalidDocument("unsupported time scalar")
            }
            speed = parsed
        }
        let destinationDuration: RationalTime
        do {
            destinationDuration = try speed.destinationDuration(forSource: sourceRange.duration)
        } catch {
            throw OTIOError.invalidModel("speed duration: \(error)")
        }
        let destRange: TimeRange
        do {
            destRange = try TimeRange(
                start: cursor,
                end: cursor + destinationDuration
            )
        } catch {
            throw OTIOError.invalidModel("destination range: \(error)")
        }

        let reference = mediaReference(dictionary)
        let schema = OTIOJSON.string(reference?["OTIO_SCHEMA"]) ?? ""
        if schema.hasPrefix("GeneratorReference.") {
            let kind = OTIOJSON.string(reference?["generator_kind"]) ?? ""
            if kind.lowercased().contains("text") {
                let content = OTIOJSON.string(dictionary["name"]) ?? "文字"
                let text = (try? ClipText(content: content)) ?? (try? ClipText(content: "文字"))
                do {
                    return try Clip(
                        assetID: AssetID(),
                        sourceKind: .text,
                        text: text,
                        sourceRange: sourceRange,
                        destRange: destRange,
                        speed: speed
                    )
                } catch {
                    throw OTIOError.invalidModel("text clip: \(error)")
                }
            }
        }
        if let target = OTIOJSON.string(reference?["target_url"]), !target.isEmpty {
            let path = URL(string: target)?.path ?? target
            let assetID = assetID(forPath: path)
            let lower = path.lowercased()
            let imageExtensions = [".png", ".jpg", ".jpeg", ".heic", ".tif", ".tiff", ".bmp", ".webp"]
            let isImage = imageExtensions.contains { lower.hasSuffix($0) }
            do {
                return try Clip(
                    assetID: assetID,
                    sourceKind: isImage ? .image : .video,
                    sourceRange: sourceRange,
                    destRange: destRange,
                    speed: speed
                )
            } catch {
                throw OTIOError.invalidModel("clip: \(error)")
            }
        }
        do {
            return try Clip(
                assetID: AssetID(),
                sourceKind: .video,
                sourceRange: sourceRange,
                destRange: destRange,
                speed: speed
            )
        } catch {
            throw OTIOError.invalidModel("missing-reference clip: \(error)")
        }
    }

    private mutating func parseStackItem(
        _ dictionary: [String: Any],
        cursor: RationalTime
    ) throws -> Clip {
        let meta = Self.metadata(dictionary)
        if let embedded = meta["clip"], embedded is [String: Any] {
            let clip = try OTIOJSON.decodeClip(from: embedded)
            guard clip.sourceKind == .sequence,
                  let nestedID = clip.nestedSequenceID
            else {
                return clip
            }
            if childSequences[nestedID] == nil {
                let tracks = try tracks(from: dictionary["children"], onVideoTrack: true)
                let markers = markers(from: dictionary["markers"], defaultColor: .orange)
                let name = OTIOJSON.string(meta["sequenceName"])
                    ?? OTIOJSON.string(dictionary["name"])
                    ?? "Nested"
                let sequence: Sequence
                do {
                    sequence = try Sequence(
                        id: nestedID,
                        name: name,
                        tracks: tracks,
                        markers: markers
                    )
                } catch {
                    throw OTIOError.invalidModel("nested sequence: \(error)")
                }
                childSequences[nestedID] = sequence
            }
            return clip
        }
        // Foreign nested stack: turn its children into a child sequence and
        // place it as a nested clip windowed by the stack's source range.
        let nestedID = SequenceID()
        let tracks = try tracks(from: dictionary["children"], onVideoTrack: true)
        let name = OTIOJSON.string(dictionary["name"]) ?? "Nested"
        let sequence: Sequence
        do {
            sequence = try Sequence(id: nestedID, name: name, tracks: tracks)
        } catch {
            throw OTIOError.invalidModel("nested sequence: \(error)")
        }
        childSequences[nestedID] = sequence
        let sourceRange: TimeRange
        if let rangeObject = dictionary["source_range"],
           let range = try? OTIOJSON.range(from: rangeObject), range.duration > .zero {
            sourceRange = range
        } else {
            var duration = sequence.duration
            if duration <= .zero {
                guard let one = try? RationalTime(num: 1, den: 1) else {
                    throw OTIOError.invalidModel("nested source range")
                }
                duration = one
            }
            guard let fallback = try? TimeRange(start: .zero, end: duration) else {
                throw OTIOError.invalidModel("nested source range")
            }
            sourceRange = fallback
        }
        let destRange: TimeRange
        do {
            destRange = try TimeRange(
                start: cursor,
                end: cursor + sourceRange.duration
            )
        } catch {
            throw OTIOError.invalidModel("nested destination range: \(error)")
        }
        do {
            return try Clip(
                assetID: AssetID(),
                sourceKind: .sequence,
                nestedSequenceID: nestedID,
                sourceRange: sourceRange,
                destRange: destRange
            )
        } catch {
            throw OTIOError.invalidModel("nested clip: \(error)")
        }
    }

    private func mediaReference(_ dictionary: [String: Any]) -> [String: Any]? {
        if let references = dictionary["media_references"] as? [String: Any] {
            let key = OTIOJSON.string(dictionary["active_media_reference_key"])
                ?? "DEFAULT_MEDIA"
            if let active = references[key] as? [String: Any] {
                return active
            }
            return references.values.compactMap { $0 as? [String: Any] }.first
        }
        return dictionary["media_reference"] as? [String: Any]
    }

    private func timeScalar(_ dictionary: [String: Any]) -> Double {
        guard let effects = dictionary["effects"] as? [[String: Any]] else {
            return 1
        }
        for effect in effects {
            let schema = OTIOJSON.string(effect["OTIO_SCHEMA"]) ?? ""
            if schema.hasPrefix("LinearTimeWarp."),
               let scalar = OTIOJSON.number(effect["time_scalar"]), scalar > 0 {
                return scalar
            }
        }
        return 1
    }
}

// swiftlint:enable file_length type_body_length function_body_length cyclomatic_complexity
