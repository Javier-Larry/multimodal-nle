// swiftlint:disable file_length type_body_length function_body_length
import Foundation
import TimelineCore

public enum OTIOError: Error, Equatable, Sendable {
    case sequenceNotFound
    case invalidJSON
    case unsupportedSchema(String)
    case invalidDocument(String)
    case invalidModel(String)
    case unsupportedPrecision
}

enum OTIOJSON {
    static let timeRangeSchema = "TimeRange.1"
    static let rationalTimeSchema = "RationalTime.1"

    static func time(_ time: RationalTime) throws -> [String: Any] {
        // OTIO carries value/rate as JSON numbers. Exact integers survive
        // until 2^53; beyond that the exchange would silently round, so refuse.
        guard time.num.magnitude < (1 << 53), time.den < (1 << 53) else {
            throw OTIOError.unsupportedPrecision
        }
        return [
            "OTIO_SCHEMA": rationalTimeSchema,
            "value": time.num,
            "rate": time.den
        ]
    }

    static func range(_ range: TimeRange) throws -> [String: Any] {
        [
            "OTIO_SCHEMA": timeRangeSchema,
            "start_time": try time(range.start),
            "duration": try time(range.duration)
        ]
    }

    static func time(from object: Any) throws -> RationalTime {
        guard let dictionary = object as? [String: Any],
              let value = number(dictionary["value"]),
              let rate = number(dictionary["rate"]),
              rate > 0
        else {
            throw OTIOError.invalidDocument("invalid RationalTime")
        }
        return try rational(value: value, rate: rate)
    }

    static func range(from object: Any) throws -> TimeRange {
        guard let dictionary = object as? [String: Any],
              let startObject = dictionary["start_time"],
              let durationObject = dictionary["duration"]
        else {
            throw OTIOError.invalidDocument("invalid TimeRange")
        }
        let start = try time(from: startObject)
        let duration = try time(from: durationObject)
        guard duration >= .zero else {
            throw OTIOError.invalidDocument("negative TimeRange duration")
        }
        do {
            return try TimeRange(
                start: start,
                end: start + duration
            )
        } catch {
            throw OTIOError.invalidDocument("unrepresentable TimeRange")
        }
    }

    static func rational(value: Double, rate: Double) throws -> RationalTime {
        let isIntegral = value.rounded() == value && rate.rounded() == rate
        if isIntegral, value.magnitude < 9e18, rate < 9e18 {
            do {
                return try RationalTime(num: Int64(value), den: Int64(rate))
            } catch {
                throw OTIOError.invalidDocument("invalid RationalTime")
            }
        }
        let seconds = value / rate
        let scaled = Int64((seconds * 1_000_000).rounded())
        do {
            return try RationalTime(num: scaled, den: 1_000_000)
        } catch {
            throw OTIOError.invalidDocument("invalid RationalTime")
        }
    }

    static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let double = value as? Double {
            return double
        }
        if let int = value as? Int {
            return Double(int)
        }
        return nil
    }

    static func clipJSON(_ clip: Clip) throws -> [String: Any] {
        let data = try JSONEncoder().encode(clip)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OTIOError.invalidJSON
        }
        return object
    }

    static func decodeClip(from object: Any) throws -> Clip {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object)
        else {
            throw OTIOError.invalidDocument("invalid embedded clip")
        }
        do {
            return try JSONDecoder().decode(Clip.self, from: data)
        } catch {
            throw OTIOError.invalidModel("embedded clip: \(error)")
        }
    }

    static func bool(_ value: Any?, default fallback: Bool) -> Bool {
        if let number = value as? NSNumber {
            return number.boolValue
        }
        if let flag = value as? Bool {
            return flag
        }
        return fallback
    }

    static func string(_ value: Any?) -> String? {
        value as? String
    }
}

/// Writes a `.mnle` sequence as OpenTimelineIO JSON.
///
/// Standard OTIO fields carry the cut so Resolve, Premiere adapters, and
/// other OTIO consumers can read it. Each clip also embeds its exact L1 JSON
/// under `metadata["mnle"]["clip"]`, so importing back into this app is
/// lossless even though OTIO has no grade/keyframe/audio-automation schema.
public enum OTIOExporter {
    public static func export(
        project: Project,
        sequenceID: SequenceID? = nil,
        assetPaths: [AssetID: String] = [:],
        assetDurations: [AssetID: RationalTime] = [:]
    ) throws -> Data {
        let sequence: Sequence
        if let sequenceID {
            guard let found = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw OTIOError.sequenceNotFound
            }
            sequence = found
        } else {
            guard let first = project.sequences.first else {
                throw OTIOError.sequenceNotFound
            }
            sequence = first
        }

        let timeline = try timelineObject(
            project: project,
            sequence: sequence,
            assetPaths: assetPaths,
            assetDurations: assetDurations
        )
        guard JSONSerialization.isValidJSONObject(timeline) else {
            throw OTIOError.invalidJSON
        }
        return try JSONSerialization.data(
            withJSONObject: timeline,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
    }

    private static func timelineObject(
        project: Project,
        sequence: Sequence,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> [String: Any] {
        let sequenceFrameRate: Any
        if let rate = sequence.frameRate {
            sequenceFrameRate = try rationalDictionary(rate)
        } else {
            sequenceFrameRate = NSNull()
        }
        let metadata: [String: Any] = [
            "mnle": [
                "sequenceID": sequence.id.description,
                "projectFrameRate": try rationalDictionary(project.frameRate),
                "sequenceFrameRate": sequenceFrameRate,
                "sequenceOrder": project.sequences.map(\.id.description)
            ]
        ]
        let stack: [String: Any] = [
            "OTIO_SCHEMA": "Stack.1",
            "name": "tracks",
            "metadata": [:],
            "source_range": NSNull(),
            "effects": [],
            "markers": try sequence.markers.map(markerObject),
            "enabled": true,
            "children": try trackObjects(
                sequence: sequence,
                project: project,
                assetPaths: assetPaths,
                assetDurations: assetDurations
            )
        ]
        return [
            "OTIO_SCHEMA": "Timeline.1",
            "name": sequence.name,
            "global_start_time": try OTIOJSON.time(.zero),
            "metadata": metadata,
            "tracks": stack
        ]
    }

    private static func rationalDictionary(_ time: RationalTime) throws -> [String: Any] {
        guard time.num.magnitude < (1 << 53), time.den < (1 << 53) else {
            throw OTIOError.unsupportedPrecision
        }
        return ["num": time.num, "den": time.den]
    }

    private static func trackObjects(
        sequence: Sequence,
        project: Project,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> [[String: Any]] {
        // OTIO stacks composite later children over earlier ones; L1 stores
        // video tracks top-first, so reverse their order for external tools.
        // Import restores the original order from trackIndex metadata.
        let indexed = Array(sequence.tracks.enumerated())
        let ordered: [(index: Int, track: Track)] = indexed.reversed().map {
            (index: $0.offset, track: $0.element)
        }
        return try ordered.map { originalIndex, track in
            try trackObject(
                track: track,
                originalIndex: originalIndex,
                project: project,
                assetPaths: assetPaths,
                assetDurations: assetDurations
            )
        }
    }

    private static func trackObject(
        track: Track,
        originalIndex: Int,
        project: Project,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> [String: Any] {
        var children: [[String: Any]] = []
        var cursor = RationalTime.zero
        for clip in track.clips {
            if clip.destRange.start > cursor, let gapDuration = try? clip.destRange.start - cursor {
                let gapRange = try TimeRange(start: .zero, end: gapDuration)
                children.append([
                    "OTIO_SCHEMA": "Gap.1",
                    "name": "Gap",
                    "metadata": [:],
                    "source_range": try OTIOJSON.range(gapRange),
                    "effects": [],
                    "markers": [],
                    "enabled": true
                ])
            }
            if clip.sourceKind == .sequence, let nestedID = clip.nestedSequenceID,
               let child = project.sequences.first(where: { $0.id == nestedID }) {
                children.append(
                    try stackItemObject(
                        clip: clip,
                        child: child,
                        project: project,
                        assetPaths: assetPaths,
                        assetDurations: assetDurations
                    )
                )
            } else {
                children.append(
                    try clipObject(
                        clip: clip,
                        assetPaths: assetPaths,
                        assetDurations: assetDurations
                    )
                )
            }
            cursor = clip.destRange.end
        }
        return [
            "OTIO_SCHEMA": "Track.1",
            "name": track.name,
            "metadata": [
                "mnle": [
                    "id": track.id.description,
                    "trackIndex": originalIndex,
                    "isMuted": track.isMuted,
                    "isHidden": track.isHidden,
                    "isLocked": track.isLocked
                ]
            ],
            "source_range": NSNull(),
            "effects": [],
            "markers": [],
            "enabled": !(track.kind == .video ? track.isHidden : track.isMuted),
            "kind": track.kind == .video ? "Video" : "Audio",
            "children": children
        ]
    }

    private static func stackItemObject(
        clip: Clip,
        child: Sequence,
        project: Project,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> [String: Any] {
        [
            "OTIO_SCHEMA": "Stack.1",
            "name": child.name,
            "metadata": [
                "mnle": [
                    "clip": try OTIOJSON.clipJSON(clip),
                    "sequenceName": child.name
                ]
            ],
            "source_range": try OTIOJSON.range(clip.sourceRange),
            "effects": [],
            "markers": try child.markers.map(markerObject),
            "enabled": true,
            "children": try trackObjects(
                sequence: child,
                project: project,
                assetPaths: assetPaths,
                assetDurations: assetDurations
            )
        ]
    }

    private static func clipObject(
        clip: Clip,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> [String: Any] {
        var effects: [[String: Any]] = []
        if !clip.speed.isNormal {
            effects.append([
                "OTIO_SCHEMA": "LinearTimeWarp.1",
                "name": "speed",
                "metadata": [:],
                "time_scalar": Double(clip.speed.num) / Double(clip.speed.den)
            ])
        }
        let reference = mediaReference(
            for: clip,
            assetPaths: assetPaths,
            assetDurations: assetDurations
        )
        return [
            "OTIO_SCHEMA": "Clip.2",
            "name": clipName(for: clip, assetPaths: assetPaths),
            "metadata": [
                "mnle": [
                    "clip": try OTIOJSON.clipJSON(clip)
                ]
            ],
            "source_range": try OTIOJSON.range(clip.sourceRange),
            "effects": effects,
            "markers": [],
            "enabled": true,
            "media_references": ["DEFAULT_MEDIA": reference],
            "active_media_reference_key": "DEFAULT_MEDIA"
        ]
    }

    private static func clipName(
        for clip: Clip,
        assetPaths: [AssetID: String]
    ) -> String {
        if let text = clip.text {
            return String(text.content.prefix(40))
        }
        if let path = assetPaths[clip.assetID] {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return clip.sourceKind.rawValue
    }

    private static func mediaReference(
        for clip: Clip,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) -> [String: Any] {
        switch clip.sourceKind {
        case .text:
            return [
                "OTIO_SCHEMA": "GeneratorReference.1",
                "name": "mnle.text",
                "metadata": [:],
                "generator_kind": "mnle.text",
                "parameters": [:],
                "available_range": NSNull()
            ]
        case .sequence, .video, .image:
            let urlString: String
            if let path = assetPaths[clip.assetID] {
                urlString = path.hasPrefix("/")
                    ? URL(fileURLWithPath: path).absoluteString
                    : path
            } else {
                urlString = ""
            }
            let availableEnd = assetDurations[clip.assetID] ?? clip.sourceRange.end
            let available: Any
            if let range = try? TimeRange(start: .zero, end: availableEnd),
               let encoded = try? OTIOJSON.range(range) {
                available = encoded
            } else {
                available = NSNull()
            }
            return [
                "OTIO_SCHEMA": "ExternalReference.1",
                "name": URL(string: urlString)?.lastPathComponent ?? clipName(
                    for: clip,
                    assetPaths: assetPaths
                ),
                "metadata": [:],
                "target_url": urlString,
                "available_range": available
            ]
        }
    }

    private static func markerObject(_ marker: Marker) throws -> [String: Any] {
        let range = try TimeRange(start: marker.time, end: marker.time)
        return [
            "OTIO_SCHEMA": "Marker.2",
            "name": marker.name,
            "metadata": [
                "mnle": [
                    "id": marker.id.description,
                    "color": marker.color.rawValue
                ]
            ],
            "marked_range": try OTIOJSON.range(range),
            "color": marker.color.otioName
        ]
    }
}

private extension MarkerColor {
    var otioName: String {
        switch self {
        case .blue: "BLUE"
        case .green: "GREEN"
        case .orange: "ORANGE"
        case .red: "RED"
        case .purple: "PURPLE"
        }
    }
}

// swiftlint:enable file_length type_body_length function_body_length
