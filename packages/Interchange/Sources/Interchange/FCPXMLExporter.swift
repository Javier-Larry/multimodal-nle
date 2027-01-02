// swiftlint:disable file_length function_body_length cyclomatic_complexity
import Foundation
import TimelineCore

/// Errors shared by the FCPXML and XMEML exporters.
///
/// Both formats are frame-addressed, so a time value that cannot be mapped onto
/// the project frame grid is reported instead of being silently rounded away.
public enum InterchangeXMLExportError: Error, Equatable, Sendable, CustomStringConvertible {
    /// No sequence matched the requested identifier (or the project has no sequence).
    case sequenceNotFound
    /// A clip refers to an asset with no source path in `assetPaths`.
    case missingAssetPath(AssetID)
    /// The clip's media or edit cannot be expressed in the target format.
    case unrepresentableClip(ClipID, reason: String)
    /// The project's frame rate cannot be expressed in the target format's timing model.
    case unsupportedFrameRate(String)
    /// A timeline time could not be converted into a non-negative frame count or rational string.
    case invalidTime(String)

    public var description: String {
        switch self {
        case .sequenceNotFound:
            return "sequence not found"
        case .missingAssetPath(let assetID):
            return "missing asset path for asset \(assetID.rawValue.uuidString)"
        case .unrepresentableClip(let clipID, let reason):
            return "clip \(clipID.rawValue.uuidString) cannot be exported: \(reason)"
        case .unsupportedFrameRate(let description):
            return "unsupported frame rate: \(description)"
        case .invalidTime(let description):
            return "invalid time: \(description)"
        }
    }
}

/// Shared lookup and escaping helpers for the XML-based exporters.
enum InterchangeXMLSupport {
    static func resolveSequence(in project: Project, sequenceID: SequenceID?) throws -> Sequence {
        if let sequenceID {
            guard let sequence = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw InterchangeXMLExportError.sequenceNotFound
            }
            return sequence
        }
        guard let sequence = project.sequences.first else {
            throw InterchangeXMLExportError.sequenceNotFound
        }
        return sequence
    }

    /// A stable, non-empty display name for an asset backed by `path`.
    static func assetName(forPath path: String) -> String {
        let name = InterchangeXMLEscaping.fileName(forPath: path)
        return name.isEmpty ? "Asset" : name
    }
}

/// Maps rational timeline times onto a project frame grid and formats FCPXML times.
///
/// FCPXML and XMEML address media by frame, so every `RationalTime` is snapped
/// to the nearest frame boundary (ties away from zero). FCPXML then prints that
/// frame as an exact rational in seconds, e.g. one frame at 30000/1001 is
/// `1001/30000s` and 30 frames are `1001/1000s`.
struct InterchangeFrameGrid: Sendable {
    let fpsNumerator: Int64
    let fpsDenominator: Int64

    init(rate: RationalTime) throws {
        guard rate.num > 0, rate.den > 0 else {
            throw InterchangeXMLExportError.unsupportedFrameRate("\(rate.num)/\(rate.den)")
        }
        self.fpsNumerator = rate.num
        self.fpsDenominator = rate.den
    }

    /// Converts a rational time in seconds into a non-negative frame count.
    func frameCount(for time: RationalTime, context: String) throws -> Int64 {
        guard time.num >= 0 else {
            throw InterchangeXMLExportError.invalidTime("\(context) is negative")
        }
        let (product, productOverflow) = time.num.multipliedReportingOverflow(by: fpsNumerator)
        let (divisor, divisorOverflow) = time.den.multipliedReportingOverflow(by: fpsDenominator)
        guard !productOverflow, !divisorOverflow, divisor > 0, product >= 0 else {
            throw InterchangeXMLExportError.invalidTime("\(context) overflows frame conversion")
        }
        let quotient = product / divisor
        let remainder = product % divisor
        let roundsUp = remainder >= divisor - remainder
        return quotient + (roundsUp ? 1 : 0)
    }

    /// Frame-aligned FCPXML rational time, e.g. `1001/30000s` for a single 29.97 fps frame.
    func fcpxmlTime(frames: Int64, context: String) throws -> String {
        guard frames >= 0 else {
            throw InterchangeXMLExportError.invalidTime("\(context) is negative")
        }
        let (scaled, overflow) = frames.multipliedReportingOverflow(by: fpsDenominator)
        guard !overflow else {
            throw InterchangeXMLExportError.invalidTime("\(context) overflows frame conversion")
        }
        let divisor = Self.greatestCommonDivisor(scaled, fpsNumerator)
        let numerator = scaled / divisor
        let denominator = fpsNumerator / divisor
        return denominator == 1 ? "\(numerator)s" : "\(numerator)/\(denominator)s"
    }

    /// Whole-number timebase and NTSC flag for XMEML `rate` elements.
    ///
    /// XMEML can only say "integer timebase, optionally NTSC (x1000/1001)", so
    /// rates such as 24000/1001, 30000/1001 and 60000/1001 map to NTSC rates and
    /// whole rates such as 24/1, 25/1 or 30/1 map to non-NTSC rates. Anything
    /// else returns `nil` and the XMEML exporter rejects it explicitly.
    var xmemlRate: (timebase: Int, ntsc: Bool)? {
        if fpsDenominator == 1, fpsNumerator > 0, fpsNumerator <= 999 {
            return (Int(fpsNumerator), false)
        }
        if fpsDenominator == 1001, fpsNumerator % 1000 == 0 {
            let base = fpsNumerator / 1000
            if base > 0, base <= 999 {
                return (Int(base), true)
            }
        }
        return nil
    }

    /// Drop-frame timecode is only meaningful for 29.97 and 59.94 rates.
    var fcpxmlTimecodeFormat: String {
        guard let rate = xmemlRate, rate.ntsc else { return "NDF" }
        return rate.timebase == 30 || rate.timebase == 60 ? "DF" : "NDF"
    }

    var fpsDescription: String {
        "\(fpsNumerator)/\(fpsDenominator)"
    }

    private static func greatestCommonDivisor(_ first: Int64, _ second: Int64) -> Int64 {
        var lhs = first
        var rhs = second
        while rhs != 0 {
            let remainder = lhs % rhs
            lhs = rhs
            rhs = remainder
        }
        return lhs == 0 ? 1 : lhs
    }
}

/// XML escaping and number formatting shared by the FCPXML and XMEML writers.
enum InterchangeXMLEscaping {
    static func attribute(_ value: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(value.utf8.count)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "&": escaped += "&amp;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            case "\"": escaped += "&quot;"
            case "'": escaped += "&apos;"
            case "\n": escaped += "&#10;"
            case "\r": escaped += "&#13;"
            case "\t": escaped += "&#9;"
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped
    }

    static func text(_ value: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(value.utf8.count)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "&": escaped += "&amp;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            case "\r": escaped += "&#13;"
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped
    }

    /// Rounds to at most three decimals and trims trailing zeros for compact XML attributes.
    static func decimal(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        var formatted = String(format: "%.3f", value)
        if formatted.contains(".") {
            while formatted.hasSuffix("0") {
                formatted.removeLast()
            }
            if formatted.hasSuffix(".") {
                formatted.removeLast()
            }
        }
        return formatted == "-0" ? "0" : formatted
    }

    /// FCPXML `src` / XMEML `pathurl` source URL for a filesystem path or an already-qualified URL.
    static func fileURLString(forPath path: String) -> String {
        if path.contains("://") { return path }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path).absoluteString }
        return path
    }

    /// XMEML is an older format that expects `file://localhost/...` for local media.
    static func xmemlPathURL(forPath path: String) -> String {
        let url = fileURLString(forPath: path)
        if url.hasPrefix("file:///") {
            return "file://localhost" + String(url.dropFirst("file://".count))
        }
        return url
    }

    static func fileName(forPath path: String) -> String {
        if path.contains("://"), let url = URL(string: path) {
            return url.lastPathComponent.isEmpty ? path : url.lastPathComponent
        }
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }
}

/// Exports a sequence as FCPXML 1.9 for Final Cut Pro and DaVinci Resolve.
///
/// Mapping notes:
/// - The timeline model has no raster size, so the frame is fixed at 1920x1080
///   (`format` r1) and every video/image clip conforms with fit.
/// - The first video track in the model is the topmost layer. FCPXML's primary
///   storyline (lane 0) is the bottom layer, so the last video track becomes the
///   spine and earlier tracks are anchored above it in lanes 1...n. Audio tracks
///   are anchored in negative lanes, one per track, in array order.
/// - Video and image clips become `asset-clip`s pointing at `<media-rep>` URLs;
///   text clips become `title` elements using the built-in Basic Title generator
///   with the clip's content, font, size, color, alignment, stroke and background.
/// - Gaps are explicit `gap` elements so sparseness is preserved.
/// - Speed is a linear `timeMap` mapping the destination duration to the source
///   duration; the clip's `start` remains its source in-point. Speed changes on
///   generated titles have no visual effect and are not emitted.
/// - Transforms become `adjust-transform` (position in percent of frame height
///   with FCP's upward Y axis, scale, counter-clockwise rotation) and
///   `adjust-blend` (opacity and integer blend mode). Images always fit because
///   the model has no crop/ken-burns export.
/// - Sequence markers are attached to the spine element that covers them; marker
///   colors do not exist in FCPXML 1.9 and are not exported.
/// - Nested sequence clips are rejected with `unrepresentableClip` because the
///   model's nested sequence cannot be flattened losslessly without duplicating
///   its media resources; export the referenced sequence separately instead.
/// - Editorial effects with no FCPXML representation here (transitionOut,
///   animation keyframes, color grade, LUT, chroma key, secondary grade, masks,
///   audio gain/fades/volume automation) are not exported.
public enum FCPXMLExporter {
    /// FCPXML document version written by this exporter.
    public static let formatVersion = "1.9"
    /// Raster size assumed by the exporter; the timeline model does not carry a frame size yet.
    public static let frameWidth = 1920
    public static let frameHeight = 1080
    /// Final Cut Pro's built-in generator identifier for text titles.
    public static let titleGeneratorUID = ".../Titles.localized/Bumper:Opener.localized/Basic Title.localized/Basic Title.moti"

    /// Exports `sequenceID` (or the first sequence when `nil`) of `project`.
    ///
    /// - Parameters:
    ///   - project: Source project.
    ///   - sequenceID: Sequence to export; `nil` selects the first sequence.
    ///   - assetPaths: Source media path (or file URL) keyed by asset ID. Required
    ///     for every non-text clip; missing entries throw `missingAssetPath`.
    ///   - assetDurations: Full source duration keyed by asset ID. Used for the
    ///     asset `duration`; the exporter never under-reports below the furthest
    ///     source range actually used by a clip.
    /// - Throws: `InterchangeXMLExportError` when the sequence is missing, an
    ///   asset path is missing, a clip cannot be represented, or a time is invalid.
    public static func export(
        project: Project,
        sequenceID: SequenceID? = nil,
        assetPaths: [AssetID: String] = [:],
        assetDurations: [AssetID: RationalTime] = [:]
    ) throws -> Data {
        let sequence = try InterchangeXMLSupport.resolveSequence(in: project, sequenceID: sequenceID)
        let grid = try InterchangeFrameGrid(rate: project.effectiveFrameRate(for: sequence))
        let plan = try makePlan(
            sequence: sequence,
            grid: grid,
            assetPaths: assetPaths,
            assetDurations: assetDurations
        )
        let xml = try render(plan: plan, sequence: sequence, grid: grid)
        return Data(xml.utf8)
    }
}

// MARK: - Plan model

private struct FCPXMLPlan {
    var assets: [FCPXMLAsset] = []
    var assetResourceIDs: [AssetID: String] = [:]
    var spine: [FCPXMLSpineEntry] = []
    var effectID: String?
}

private struct FCPXMLAsset {
    let id: String
    let uid: String
    let name: String
    let path: String
    let durationFrames: Int64
    let hasVideo: Bool
    let hasAudio: Bool
    let hasMovingVideo: Bool
}

private struct FCPXMLSpeed {
    let destFrames: Int64
    let sourceFrames: Int64
}

private struct FCPXMLResolvedClip {
    let clipID: ClipID
    let assetID: AssetID?
    let source: Clip
    let text: ClipText?
    let isVideoTrack: Bool
    let lane: Int
    let enabled: Bool
    let srcEnable: String
    let name: String
    let destStart: Int64
    let destEnd: Int64
    let sourceStart: Int64
    let sourceEnd: Int64
    let speed: FCPXMLSpeed?
}

private struct FCPXMLMarker {
    let frames: Int64
    let name: String
}

private struct FCPXMLSpineEntry {
    /// `nil` means an explicit gap.
    let clip: FCPXMLResolvedClip?
    let offsetFrames: Int64
    let startFrames: Int64
    let durationFrames: Int64
    var anchored: [FCPXMLResolvedClip] = []
    var markers: [FCPXMLMarker] = []
}

// MARK: - Planning

private extension FCPXMLExporter {
    static func makePlan(
        sequence: Sequence,
        grid: InterchangeFrameGrid,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> FCPXMLPlan {
        var plan = FCPXMLPlan()
        let trackIndices = Array(sequence.tracks.indices)
        let videoTrackIndices = trackIndices.filter { sequence.tracks[$0].kind == .video }
        let audioTrackIndices = trackIndices.filter { sequence.tracks[$0].kind == .audio }
        // Model array order is top-first; FCPXML's spine is the bottom layer.
        let primaryTrackIndex = videoTrackIndices.last

        var resolvedByTrack: [Int: [FCPXMLResolvedClip]] = [:]
        var assetOrder: [AssetID] = []
        var assetPathsByID: [AssetID: String] = [:]
        var assetHasVideo: [AssetID: Bool] = [:]
        var assetHasAudio: [AssetID: Bool] = [:]
        var assetHasMovingVideo: [AssetID: Bool] = [:]
        var assetMaxSourceEnd: [AssetID: Int64] = [:]
        var totalFrames: Int64 = 0
        var hasTitle = false

        for (trackIndex, track) in sequence.tracks.enumerated() {
            let videoOrdinal = videoTrackIndices.firstIndex(of: trackIndex)
            let audioOrdinal = audioTrackIndices.firstIndex(of: trackIndex)
            let isPrimary = trackIndex == primaryTrackIndex
            let lane: Int
            if let audioOrdinal {
                lane = -(audioOrdinal + 1)
            } else if let videoOrdinal {
                lane = videoTrackIndices.count - 1 - videoOrdinal
            } else {
                lane = 0
            }

            var resolvedClips: [FCPXMLResolvedClip] = []
            for clip in track.clips {
                let id = clip.id
                if clip.sourceKind == .sequence || clip.nestedSequenceID != nil {
                    throw InterchangeXMLExportError.unrepresentableClip(
                        id,
                        reason: "nested sequence clips are not embedded; export the referenced sequence separately"
                    )
                }
                let destStart = try grid.frameCount(for: clip.destRange.start, context: "clip \(id) destination start")
                let destEnd = try grid.frameCount(for: clip.destRange.end, context: "clip \(id) destination end")
                let sourceStart = try grid.frameCount(for: clip.sourceRange.start, context: "clip \(id) source start")
                let sourceEnd = try grid.frameCount(for: clip.sourceRange.end, context: "clip \(id) source end")
                guard destEnd > destStart, sourceEnd > sourceStart else {
                    throw InterchangeXMLExportError.invalidTime("clip \(id) is shorter than one frame")
                }
                if destEnd > totalFrames { totalFrames = destEnd }

                let isText = clip.sourceKind == .text
                var text: ClipText?
                var assetID: AssetID?
                var name = "Clip"
                var srcEnable = "all"

                if isText {
                    guard let clipText = clip.text else {
                        throw InterchangeXMLExportError.unrepresentableClip(id, reason: "text clip has no text content")
                    }
                    guard track.kind == .video else {
                        throw InterchangeXMLExportError.unrepresentableClip(
                            id,
                            reason: "text clips can only be exported on video tracks"
                        )
                    }
                    text = clipText
                    hasTitle = true
                    let trimmed = clipText.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    name = trimmed.isEmpty ? "Title" : String(trimmed.prefix(40))
                } else {
                    if track.kind == .audio, clip.sourceKind == .image {
                        throw InterchangeXMLExportError.unrepresentableClip(
                            id,
                            reason: "still-image clips have no audio to export on an audio track"
                        )
                    }
                    guard let path = assetPaths[clip.assetID], !path.isEmpty else {
                        throw InterchangeXMLExportError.missingAssetPath(clip.assetID)
                    }
                    assetID = clip.assetID
                    name = InterchangeXMLSupport.assetName(forPath: path)
                    if !assetOrder.contains(clip.assetID) {
                        assetOrder.append(clip.assetID)
                        assetPathsByID[clip.assetID] = path
                    }
                    assetHasMovingVideo[clip.assetID, default: false] =
                        assetHasMovingVideo[clip.assetID, default: false] || (track.kind == .video && clip.sourceKind == .video)
                    if track.kind == .video {
                        assetHasVideo[clip.assetID] = true
                        // Stills and generated sources carry no embedded audio.
                        let hasEmbeddedAudio = clip.sourceKind == .video && clip.audioMode == .embedded
                        if hasEmbeddedAudio, !track.isMuted {
                            assetHasAudio[clip.assetID] = true
                        }
                        srcEnable = (hasEmbeddedAudio && !track.isMuted) ? "all" : "video"
                    } else {
                        assetHasAudio[clip.assetID] = true
                        srcEnable = "audio"
                    }
                    assetMaxSourceEnd[clip.assetID] = max(assetMaxSourceEnd[clip.assetID] ?? 0, sourceEnd)
                }

                let isEnabled: Bool
                if track.kind == .audio {
                    isEnabled = !track.isMuted && clip.audioMode != .muted
                } else {
                    isEnabled = !track.isHidden
                }

                // Titles generate their own pixels; speed on a generated title has no effect.
                let speed: FCPXMLSpeed?
                if !isText, !clip.speed.isNormal {
                    speed = FCPXMLSpeed(destFrames: destEnd - destStart, sourceFrames: sourceEnd - sourceStart)
                } else {
                    speed = nil
                }

                resolvedClips.append(
                    FCPXMLResolvedClip(
                        clipID: id,
                        assetID: assetID,
                        source: clip,
                        text: text,
                        isVideoTrack: track.kind == .video,
                        lane: lane,
                        enabled: isEnabled,
                        srcEnable: srcEnable,
                        name: name,
                        destStart: destStart,
                        destEnd: destEnd,
                        sourceStart: sourceStart,
                        sourceEnd: sourceEnd,
                        speed: speed
                    )
                )
            }
            resolvedByTrack[trackIndex] = resolvedClips.sorted { $0.destStart < $1.destStart }
        }

        // Resource IDs: format r1, assets r2..., optional title effect last.
        for (index, assetID) in assetOrder.enumerated() {
            guard let path = assetPathsByID[assetID] else {
                throw InterchangeXMLExportError.missingAssetPath(assetID)
            }
            let maxSource = max(assetMaxSourceEnd[assetID] ?? 0, 1)
            var durationFrames = maxSource
            if let supplied = assetDurations[assetID] {
                let suppliedFrames = try grid.frameCount(for: supplied, context: "asset \(assetID) duration")
                durationFrames = max(durationFrames, suppliedFrames)
            }
            let resourceID = "r\(index + 2)"
            plan.assetResourceIDs[assetID] = resourceID
            plan.assets.append(
                FCPXMLAsset(
                    id: resourceID,
                    uid: "mnle.\(assetID.rawValue.uuidString.lowercased())",
                    name: InterchangeXMLSupport.assetName(forPath: path),
                    path: path,
                    durationFrames: durationFrames,
                    hasVideo: assetHasVideo[assetID] ?? false,
                    hasAudio: assetHasAudio[assetID] ?? false,
                    hasMovingVideo: assetHasMovingVideo[assetID] ?? false
                )
            )
        }
        if hasTitle {
            plan.effectID = "r\(assetOrder.count + 2)"
        }

        // Primary storyline: primary track clips plus explicit gaps covering [0, totalFrames).
        var spine: [FCPXMLSpineEntry] = []
        if let primaryTrackIndex {
            let primaryClips = resolvedByTrack[primaryTrackIndex] ?? []
            var cursor: Int64 = 0
            for clip in primaryClips {
                guard clip.destStart < totalFrames else { break }
                if clip.destStart > cursor {
                    spine.append(
                        FCPXMLSpineEntry(
                            clip: nil,
                            offsetFrames: cursor,
                            startFrames: 0,
                            durationFrames: clip.destStart - cursor
                        )
                    )
                }
                spine.append(
                    FCPXMLSpineEntry(
                        clip: clip,
                        offsetFrames: clip.destStart,
                        startFrames: clip.sourceStart,
                        durationFrames: clip.destEnd - clip.destStart
                    )
                )
                cursor = max(cursor, clip.destEnd)
            }
            if cursor < totalFrames {
                spine.append(
                    FCPXMLSpineEntry(clip: nil, offsetFrames: cursor, startFrames: 0, durationFrames: totalFrames - cursor)
                )
            }
        } else if totalFrames > 0 {
            // Audio-only sequence: a single gap carries every anchored audio clip.
            spine.append(FCPXMLSpineEntry(clip: nil, offsetFrames: 0, startFrames: 0, durationFrames: totalFrames))
        }

        // Anchored clips: every clip outside the primary storyline, including
        // clips that belong to the primary track when there is no video track.
        for (trackIndex, track) in sequence.tracks.enumerated() {
            let isPrimaryTrack = trackIndex == primaryTrackIndex
            guard !isPrimaryTrack else { continue }
            for clip in resolvedByTrack[trackIndex] ?? [] {
                guard let hostIndex = spine.firstIndex(where: {
                    $0.offsetFrames <= clip.destStart && clip.destStart < $0.offsetFrames + $0.durationFrames
                }) else {
                    throw InterchangeXMLExportError.unrepresentableClip(
                        clip.clipID,
                        reason: "no spine host covers the connected clip"
                    )
                }
                spine[hostIndex].anchored.append(clip)
            }
        }

        // Markers attach to the spine element whose time range covers them; the
        // final element hosts markers at or beyond the end of the sequence.
        for marker in sequence.markers {
            let frames = try grid.frameCount(for: marker.time, context: "marker \(marker.id)")
            guard !spine.isEmpty else { continue }
            let hostIndex = spine.firstIndex(where: { $0.offsetFrames <= frames && frames < $0.offsetFrames + $0.durationFrames })
                ?? (spine.count - 1)
            spine[hostIndex].markers.append(FCPXMLMarker(frames: frames, name: marker.name))
        }

        plan.spine = spine
        return plan
    }
}

// MARK: - Rendering

private struct FCPXMLElement {
    let tag: String
    let attributes: [String]
    let content: [String]

    func render(indent: String) -> [String] {
        let open = "<\(tag) \(attributes.joined(separator: " "))"
        if content.isEmpty { return ["\(indent)\(open)/>"] }
        var lines = ["\(indent)\(open)>"]
        for line in content {
            lines.append("\(indent)    \(line)")
        }
        lines.append("\(indent)</\(tag)>")
        return lines
    }
}

private extension FCPXMLExporter {
    static func render(plan: FCPXMLPlan, sequence: Sequence, grid: InterchangeFrameGrid) throws -> String {
        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<!DOCTYPE fcpxml>")
        lines.append("<fcpxml version=\"\(formatVersion)\">")
        lines.append("    <resources>")
        let frameDuration = try grid.fcpxmlTime(frames: 1, context: "frame duration")
        lines.append(
            "        <format id=\"r1\" frameDuration=\"\(frameDuration)\" width=\"\(frameWidth)\" "
                + "height=\"\(frameHeight)\" colorSpace=\"1-1-1 (Rec. 709)\"/>"
        )
        for asset in plan.assets {
            lines.append(contentsOf: try renderAsset(asset, grid: grid))
        }
        if let effectID = plan.effectID {
            lines.append("        <effect id=\"\(effectID)\" name=\"Basic Title\" uid=\"\(titleGeneratorUID)\"/>")
        }
        lines.append("    </resources>")
        let sequenceName = InterchangeXMLEscaping.attribute(sequence.name)
        lines.append("    <library>")
        lines.append("        <event name=\"\(sequenceName)\">")
        lines.append("            <project name=\"\(sequenceName)\">")
        let duration = try grid.fcpxmlTime(frames: totalFrames(of: plan), context: "sequence duration")
        lines.append(
            "                <sequence format=\"r1\" duration=\"\(duration)\" tcStart=\"0s\" "
                + "tcFormat=\"\(grid.fcpxmlTimecodeFormat)\" audioLayout=\"stereo\" audioRate=\"48k\">"
        )
        var styleCounter = 0
        if plan.spine.isEmpty {
            lines.append("                    <spine/>")
        } else {
            lines.append("                    <spine>")
            for entry in plan.spine {
                lines.append(contentsOf: try renderSpineEntry(entry, plan: plan, grid: grid, styleCounter: &styleCounter))
            }
            lines.append("                    </spine>")
        }
        lines.append("                </sequence>")
        lines.append("            </project>")
        lines.append("        </event>")
        lines.append("    </library>")
        lines.append("</fcpxml>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func totalFrames(of plan: FCPXMLPlan) -> Int64 {
        plan.spine.reduce(0) { max($0, $1.offsetFrames + $1.durationFrames) }
    }

    static func renderAsset(_ asset: FCPXMLAsset, grid: InterchangeFrameGrid) throws -> [String] {
        let duration = try grid.fcpxmlTime(frames: asset.durationFrames, context: "asset duration")
        var attributes: [String] = [
            "id=\"\(asset.id)\"",
            "name=\"\(InterchangeXMLEscaping.attribute(asset.name))\"",
            "uid=\"\(InterchangeXMLEscaping.attribute(asset.uid))\"",
            "start=\"0s\"",
            "duration=\"\(duration)\"",
            "hasVideo=\"\(asset.hasVideo ? "1" : "0")\"",
            "hasAudio=\"\(asset.hasAudio ? "1" : "0")\""
        ]
        if asset.hasMovingVideo {
            attributes.append("format=\"r1\"")
        }
        if asset.hasAudio {
            attributes.append(contentsOf: ["audioSources=\"1\"", "audioChannels=\"2\"", "audioRate=\"48000\""])
        }
        let source = InterchangeXMLEscaping.fileURLString(forPath: asset.path)
        return [
            "        <asset \(attributes.joined(separator: " "))>",
            "            <media-rep kind=\"original-media\" src=\"\(InterchangeXMLEscaping.attribute(source))\"/>",
            "        </asset>"
        ]
    }

    static func renderSpineEntry(
        _ entry: FCPXMLSpineEntry,
        plan: FCPXMLPlan,
        grid: InterchangeFrameGrid,
        styleCounter: inout Int
    ) throws -> [String] {
        let indent = "                        "
        let offsetTime = try grid.fcpxmlTime(frames: entry.offsetFrames, context: "spine offset")
        let startTime = try grid.fcpxmlTime(frames: entry.startFrames, context: "spine start")
        let durationTime = try grid.fcpxmlTime(frames: entry.durationFrames, context: "spine duration")

        var content: [String] = []
        let element: FCPXMLElement
        if let clip = entry.clip {
            element = try makeElement(
                for: clip,
                lane: nil,
                offsetFrames: entry.offsetFrames,
                plan: plan,
                grid: grid,
                styleCounter: &styleCounter
            )
        } else {
            element = FCPXMLElement(
                tag: "gap",
                attributes: [
                    "name=\"Gap\"",
                    "offset=\"\(offsetTime)\"",
                    "start=\"\(startTime)\"",
                    "duration=\"\(durationTime)\""
                ],
                content: []
            )
        }

        // Anchored children are clocked relative to the host's `start` value.
        for anchored in entry.anchored {
            let anchoredOffset = entry.startFrames + (anchored.destStart - entry.offsetFrames)
            let child = try makeElement(
                for: anchored,
                lane: anchored.lane,
                offsetFrames: anchoredOffset,
                plan: plan,
                grid: grid,
                styleCounter: &styleCounter
            )
            content.append(contentsOf: child.render(indent: ""))
        }
        for marker in entry.markers {
            let markerFrames = entry.startFrames + (marker.frames - entry.offsetFrames)
            let markerTime = try grid.fcpxmlTime(frames: markerFrames, context: "marker time")
            content.append(
                "<marker start=\"\(markerTime)\" duration=\"0s\" value=\"\(InterchangeXMLEscaping.attribute(marker.name))\"/>"
            )
        }

        let host = FCPXMLElement(tag: element.tag, attributes: element.attributes, content: element.content + content)
        return host.render(indent: indent)
    }

    // swiftlint:disable:next function_parameter_count
    static func makeElement(
        for clip: FCPXMLResolvedClip,
        lane: Int?,
        offsetFrames: Int64,
        plan: FCPXMLPlan,
        grid: InterchangeFrameGrid,
        styleCounter: inout Int
    ) throws -> FCPXMLElement {
        let offsetTime = try grid.fcpxmlTime(frames: offsetFrames, context: "clip offset")
        let startTime = try grid.fcpxmlTime(frames: clip.sourceStart, context: "clip start")
        let durationTime = try grid.fcpxmlTime(frames: clip.destEnd - clip.destStart, context: "clip duration")

        if let text = clip.text {
            guard let effectID = plan.effectID else {
                throw InterchangeXMLExportError.unrepresentableClip(clip.clipID, reason: "title generator resource is missing")
            }
            var attributes: [String] = ["ref=\"\(effectID)\""]
            if let lane { attributes.append("lane=\"\(lane)\"") }
            attributes.append(contentsOf: [
                "offset=\"\(offsetTime)\"",
                "name=\"\(InterchangeXMLEscaping.attribute(clip.name))\"",
                "start=\"\(startTime)\"",
                "duration=\"\(durationTime)\"",
                "role=\"titles\""
            ])
            if !clip.enabled { attributes.append("enabled=\"0\"") }

            var content = titleContent(text, styleCounter: &styleCounter)
            if let transform = transformElement(source: clip.source) { content.append(transform) }
            if let blend = blendElement(source: clip.source) { content.append(blend) }
            return FCPXMLElement(tag: "title", attributes: attributes, content: content)
        }

        guard let assetID = clip.assetID, let resourceID = plan.assetResourceIDs[assetID] else {
            throw InterchangeXMLExportError.unrepresentableClip(clip.clipID, reason: "asset resource is missing")
        }
        var attributes: [String] = ["ref=\"\(resourceID)\""]
        if let lane { attributes.append("lane=\"\(lane)\"") }
        attributes.append(contentsOf: [
            "offset=\"\(offsetTime)\"",
            "name=\"\(InterchangeXMLEscaping.attribute(clip.name))\"",
            "start=\"\(startTime)\"",
            "duration=\"\(durationTime)\""
        ])
        if clip.srcEnable != "all" { attributes.append("srcEnable=\"\(clip.srcEnable)\"") }
        if !clip.enabled { attributes.append("enabled=\"0\"") }

        var content: [String] = []
        if let speed = clip.speed {
            let destTime = try grid.fcpxmlTime(frames: speed.destFrames, context: "time map end")
            let sourceTime = try grid.fcpxmlTime(frames: speed.sourceFrames, context: "time map source end")
            content.append(contentsOf: [
                "<timeMap>",
                "    <timept time=\"0s\" value=\"0s\" interp=\"linear\"/>",
                "    <timept time=\"\(destTime)\" value=\"\(sourceTime)\" interp=\"linear\"/>",
                "</timeMap>"
            ])
        }
        if clip.isVideoTrack {
            content.append("<adjust-conform type=\"fit\"/>")
            if let transform = transformElement(source: clip.source) { content.append(transform) }
            if let blend = blendElement(source: clip.source) { content.append(blend) }
        }
        return FCPXMLElement(tag: "asset-clip", attributes: attributes, content: content)
    }

    static func titleContent(_ text: ClipText, styleCounter: inout Int) -> [String] {
        let styleID = "ts\(styleCounter)"
        styleCounter += 1
        let points = max(1, Int((text.fontSize * Double(frameHeight)).rounded()))
        var styleAttributes: [String] = [
            "font=\"\(InterchangeXMLEscaping.attribute(text.fontName ?? "Helvetica"))\"",
            "fontSize=\"\(points)\"",
            "fontFace=\"Regular\"",
            "fontColor=\"\(opaqueColor(text.color))\"",
            "alignment=\"\(text.alignment.rawValue)\""
        ]
        if text.strokeWidth > 0 {
            styleAttributes.append("strokeColor=\"\(opaqueColor(text.strokeColor))\"")
            styleAttributes.append(
                "strokeWidth=\"\(InterchangeXMLEscaping.decimal(text.strokeWidth * Double(frameHeight)))\""
            )
        }
        if let background = text.backgroundColor {
            styleAttributes.append(
                "backgroundColor=\"\(rgbComponents(background)) \(InterchangeXMLEscaping.decimal(text.backgroundOpacity))\""
            )
        }
        return [
            "<text>",
            "    <text-style ref=\"\(styleID)\">\(InterchangeXMLEscaping.text(text.content))</text-style>",
            "</text>",
            "<text-style-def id=\"\(styleID)\">",
            "    <text-style \(styleAttributes.joined(separator: " "))/>",
            "</text-style-def>"
        ]
    }

    static func rgbComponents(_ color: ClipColorRGB) -> String {
        [
            InterchangeXMLEscaping.decimal(color.red),
            InterchangeXMLEscaping.decimal(color.green),
            InterchangeXMLEscaping.decimal(color.blue)
        ].joined(separator: " ")
    }

    static func opaqueColor(_ color: ClipColorRGB) -> String {
        "\(rgbComponents(color)) 1"
    }

    /// FCP positions are percentages of the frame height with a Y axis pointing
    /// up; the model stores fractions of the frame width/height with Y down and
    /// clockwise rotation. `scale` multiplies the conformed picture directly.
    static func transformElement(source: Clip) -> String? {
        let transform = source.transform
        let hasGeometry = transform.positionX != 0
            || transform.positionY != 0
            || transform.scale != 1
            || transform.rotationDegrees != 0
        guard hasGeometry else { return nil }
        var attributes: [String] = []
        if transform.positionX != 0 || transform.positionY != 0 {
            let horizontal = transform.positionX * (Double(frameWidth) / Double(frameHeight)) * 100
            let vertical = -transform.positionY * 100
            attributes.append(
                "position=\"\(InterchangeXMLEscaping.decimal(horizontal)) \(InterchangeXMLEscaping.decimal(vertical))\""
            )
        }
        if transform.scale != 1 {
            let scale = InterchangeXMLEscaping.decimal(transform.scale)
            attributes.append("scale=\"\(scale) \(scale)\"")
        }
        if transform.rotationDegrees != 0 {
            attributes.append("rotation=\"\(InterchangeXMLEscaping.decimal(-transform.rotationDegrees))\"")
        }
        return "<adjust-transform \(attributes.joined(separator: " "))/>"
    }

    /// FCPXML blend modes are integer codes; `amount` doubles as opacity.
    static func blendElement(source: Clip) -> String? {
        let mode = blendModeCode(source.blendMode)
        let opacity = min(max(source.transform.opacity, 0), 1)
        guard mode != 0 || opacity != 1 else { return nil }
        return "<adjust-blend amount=\"\(InterchangeXMLEscaping.decimal(opacity))\" mode=\"\(mode)\"/>"
    }

    static func blendModeCode(_ mode: ClipBlendMode) -> Int {
        switch mode {
        case .normal: return 0
        case .multiply: return 4
        case .add: return 8
        case .screen: return 10
        }
    }
}

// swiftlint:enable file_length function_body_length cyclomatic_complexity
