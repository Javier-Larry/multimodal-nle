// swiftlint:disable file_length function_body_length cyclomatic_complexity
import Foundation
import TimelineCore

/// Exports a sequence as XMEML version 5 (the Final Cut Pro 7 XML interchange format).
///
/// Mapping notes:
/// - The timeline model has no raster size, so the frame is fixed at 1920x1080.
///   Clip positions (`in`, `out`, `start`, `end`, `duration`) are frame counts on
///   the project frame grid; the model's top-first video tracks are emitted
///   bottom-first (V1 first) so XMEML's stacking order matches what the renderer
///   shows.
/// - Video and image clips become `clipitem`s with inline `file` references whose
///   `pathurl` points at the supplied asset path. Audio tracks become XMEML audio
///   tracks; embedded clip audio on video tracks is not duplicated into audio
///   tracks because the model treats it as part of the video clip. Still images
///   carry `<stillframe>TRUE</stillframe>` and a file duration in minutes, as the
///   FCP 7 interchange documentation specifies.
/// - Text clips become `generatoritem`s using the FCP 7 Text generator with the
///   clip's content, font, size, color (0-255 channel values), alignment and
///   origin. Bold/italic styling and stroke/background are not expressible.
/// - Gaps are implicit: a clip's `start`/`end` positions encode the empty space,
///   exactly as XMEML does natively.
/// - Speed changes are exported as a Time Remap (`timeremap`) motion filter with
///   the speed percentage and a two-keyframe `graphdict` remap.
/// - XMEML has no portable representation for transforms, blend modes, opacity,
///   markers, color grading, LUTs, chroma keys, masks, audio automation or
///   transitions in this writer, so those fields are not exported.
/// - Nested sequence clips are rejected with `unrepresentableClip` rather than
///   silently flattened; export the referenced sequence separately.
/// - XMEML can only express integer and NTSC (x1000/1001) frame rates; other
///   project rates throw `unsupportedFrameRate`.
public enum XMEMLExporter {
    /// XMEML document version written by this exporter.
    public static let version = "5"
    /// Raster size assumed by the exporter; the timeline model does not carry a frame size yet.
    public static let frameWidth = 1920
    public static let frameHeight = 1080
    public static let audioSampleRate = 48000
    public static let audioBitDepth = 16

    /// Exports `sequenceID` (or the first sequence when `nil`) of `project`.
    ///
    /// - Parameters:
    ///   - project: Source project.
    ///   - sequenceID: Sequence to export; `nil` selects the first sequence.
    ///   - assetPaths: Source media path (or file URL) keyed by asset ID. Required
    ///     for every non-text clip; missing entries throw `missingAssetPath`.
    ///   - assetDurations: Full source duration keyed by asset ID. Used for the
    ///     file `duration`; the exporter never under-reports below the furthest
    ///     source range actually used by a clip.
    /// - Throws: `InterchangeXMLExportError` when the sequence is missing, an
    ///   asset path is missing, the frame rate is not XMEML-expressible, a clip
    ///   cannot be represented, or a time is invalid.
    public static func export(
        project: Project,
        sequenceID: SequenceID? = nil,
        assetPaths: [AssetID: String] = [:],
        assetDurations: [AssetID: RationalTime] = [:]
    ) throws -> Data {
        let sequence = try InterchangeXMLSupport.resolveSequence(in: project, sequenceID: sequenceID)
        let grid = try InterchangeFrameGrid(rate: project.effectiveFrameRate(for: sequence))
        guard let rate = grid.xmemlRate else {
            throw InterchangeXMLExportError.unsupportedFrameRate(
                "\(grid.fpsDescription) cannot be expressed as an XMEML integer or NTSC timebase"
            )
        }
        let plan = try makePlan(
            sequence: sequence,
            grid: grid,
            assetPaths: assetPaths,
            assetDurations: assetDurations
        )
        let xml = render(plan: plan, sequence: sequence, rate: rate)
        return Data(xml.utf8)
    }
}

// MARK: - Plan model

private struct XMEMLPlan {
    let durationFrames: Int64
    let videoTracks: [XMEMLTrack]
    let audioTracks: [XMEMLTrack]
    let files: [String: XMEMLFile]
}

private struct XMEMLTrack {
    let enabled: Bool
    let locked: Bool
    let items: [XMEMLItem]
}

private enum XMEMLItem {
    case asset(XMEMLAssetItem)
    case title(XMEMLTitleItem)
}

private struct XMEMLAssetItem {
    let id: String
    let isAudio: Bool
    let name: String
    let enabled: Bool
    let durationFrames: Int64
    let inFrames: Int64
    let outFrames: Int64
    let startFrames: Int64
    let endFrames: Int64
    let fileID: String
    let isStill: Bool
    let speed: XMEMLSpeed?
}

private struct XMEMLTitleItem {
    let id: String
    let name: String
    let enabled: Bool
    let durationFrames: Int64
    let inFrames: Int64
    let outFrames: Int64
    let startFrames: Int64
    let endFrames: Int64
    let text: ClipText
}

private struct XMEMLSpeed {
    let destFrames: Int64
    let sourceIn: Int64
    let sourceOut: Int64
    let percent: String
}

private struct XMEMLFile {
    let id: String
    let name: String
    let path: String
    let isAudio: Bool
    let isStill: Bool
    /// Frames for moving media; minutes for still images, matching FCP 7's convention.
    let duration: Int64
}

private struct XMEMLResolvedClip {
    let clip: Clip
    let isAudio: Bool
    let text: ClipText?
    let name: String
    let assetID: AssetID?
    let path: String?
    let isStill: Bool
    let enabled: Bool
    let destStart: Int64
    let destEnd: Int64
    let sourceStart: Int64
    let sourceEnd: Int64
    let speed: XMEMLSpeed?
}

private struct XMEMLTrackDraft {
    let isAudio: Bool
    let enabled: Bool
    let locked: Bool
    let clips: [XMEMLResolvedClip]
}

// MARK: - Planning

private extension XMEMLExporter {
    static func makePlan(
        sequence: Sequence,
        grid: InterchangeFrameGrid,
        assetPaths: [AssetID: String],
        assetDurations: [AssetID: RationalTime]
    ) throws -> XMEMLPlan {
        var totalFrames: Int64 = 0
        var assetOrder: [AssetID] = []
        var assetMaxSourceOut: [AssetID: Int64] = [:]
        var tracks: [XMEMLTrackDraft] = []

        for track in sequence.tracks {
            let isAudio = track.kind == .audio
            var resolvedClips: [XMEMLResolvedClip] = []
            for clip in track.clips {
                let clipID = clip.id
                if clip.sourceKind == .sequence || clip.nestedSequenceID != nil {
                    throw InterchangeXMLExportError.unrepresentableClip(
                        clipID,
                        reason: "nested sequence clips are not embedded; export the referenced sequence separately"
                    )
                }
                let destStart = try grid.frameCount(for: clip.destRange.start, context: "clip \(clipID) destination start")
                let destEnd = try grid.frameCount(for: clip.destRange.end, context: "clip \(clipID) destination end")
                let sourceStart = try grid.frameCount(for: clip.sourceRange.start, context: "clip \(clipID) source start")
                let sourceEnd = try grid.frameCount(for: clip.sourceRange.end, context: "clip \(clipID) source end")
                guard destEnd > destStart, sourceEnd > sourceStart else {
                    throw InterchangeXMLExportError.invalidTime("clip \(clipID) is shorter than one frame")
                }
                totalFrames = max(totalFrames, destEnd)

                if clip.sourceKind == .text {
                    guard let text = clip.text else {
                        throw InterchangeXMLExportError.unrepresentableClip(clipID, reason: "text clip has no text content")
                    }
                    guard !isAudio else {
                        throw InterchangeXMLExportError.unrepresentableClip(
                            clipID,
                            reason: "text clips can only be exported on video tracks"
                        )
                    }
                    let trimmed = text.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = trimmed.isEmpty ? "Title" : String(trimmed.prefix(40))
                    resolvedClips.append(
                        XMEMLResolvedClip(
                            clip: clip,
                            isAudio: false,
                            text: text,
                            name: name,
                            assetID: nil,
                            path: nil,
                            isStill: false,
                            enabled: !track.isHidden,
                            destStart: destStart,
                            destEnd: destEnd,
                            sourceStart: sourceStart,
                            sourceEnd: sourceEnd,
                            speed: nil
                        )
                    )
                    continue
                }

                if isAudio, clip.sourceKind == .image {
                    throw InterchangeXMLExportError.unrepresentableClip(
                        clipID,
                        reason: "still-image clips have no audio to export on an audio track"
                    )
                }
                guard let path = assetPaths[clip.assetID], !path.isEmpty else {
                    throw InterchangeXMLExportError.missingAssetPath(clip.assetID)
                }
                let isStill = clip.sourceKind == .image
                if !assetOrder.contains(clip.assetID) {
                    assetOrder.append(clip.assetID)
                }
                assetMaxSourceOut[clip.assetID] = max(assetMaxSourceOut[clip.assetID] ?? 0, sourceEnd)

                let enabled: Bool
                if isAudio {
                    enabled = !track.isMuted && clip.audioMode != .muted
                } else {
                    enabled = !track.isHidden
                }
                let speed: XMEMLSpeed?
                if !clip.speed.isNormal, !isStill {
                    let percent = InterchangeXMLEscaping.decimal(
                        Double(clip.speed.num) / Double(clip.speed.den) * 100
                    )
                    speed = XMEMLSpeed(
                        destFrames: destEnd - destStart,
                        sourceIn: sourceStart,
                        sourceOut: sourceEnd,
                        percent: percent
                    )
                } else {
                    speed = nil
                }
                resolvedClips.append(
                    XMEMLResolvedClip(
                        clip: clip,
                        isAudio: isAudio,
                        text: nil,
                        name: InterchangeXMLSupport.assetName(forPath: path),
                        assetID: clip.assetID,
                        path: path,
                        isStill: isStill,
                        enabled: enabled,
                        destStart: destStart,
                        destEnd: destEnd,
                        sourceStart: sourceStart,
                        sourceEnd: sourceEnd,
                        speed: speed
                    )
                )
            }
            let enabled: Bool
            if isAudio {
                enabled = !track.isMuted
            } else {
                enabled = !track.isHidden
            }
            tracks.append(
                XMEMLTrackDraft(
                    isAudio: isAudio,
                    enabled: enabled,
                    locked: track.isLocked,
                    clips: resolvedClips.sorted { $0.destStart < $1.destStart }
                )
            )
        }

        // Assets referenced both as picture and as sound get separate XMEML file
        // definitions because a `file` element describes only one media kind.
        var files: [String: XMEMLFile] = [:]
        var nextTitleItem = 1
        var nextClipItem = 1
        var fileCounter = 0

        func file(for clip: XMEMLResolvedClip, isAudio: Bool) throws -> XMEMLFile {
            guard let assetID = clip.assetID, let path = clip.path else {
                throw InterchangeXMLExportError.missingAssetPath(clip.clip.assetID)
            }
            let key = "\(assetID.rawValue.uuidString)-\(isAudio ? "audio" : "video")"
            if let existing = files[key] { return existing }
            fileCounter += 1
            let fileID = "file-\(fileCounter)"
            let maxSourceOut = assetMaxSourceOut[assetID] ?? clip.sourceEnd
            let duration: Int64
            if clip.isStill {
                let fpsSeconds = Double(grid.fpsNumerator) / Double(grid.fpsDenominator)
                let seconds = Double(max(maxSourceOut, totalFrames)) / fpsSeconds
                duration = max(1, Int64(ceil(seconds / 60.0)))
            } else {
                var frames = max(maxSourceOut, 1)
                if let supplied = assetDurations[assetID] {
                    let suppliedFrames = try grid.frameCount(for: supplied, context: "asset \(assetID) duration")
                    frames = max(frames, suppliedFrames)
                }
                duration = frames
            }
            let created = XMEMLFile(
                id: fileID,
                name: InterchangeXMLSupport.assetName(forPath: path),
                path: path,
                isAudio: isAudio,
                isStill: clip.isStill,
                duration: duration
            )
            files[key] = created
            return created
        }

        func itemID(text: Bool) -> String {
            if text {
                defer { nextTitleItem += 1 }
                return "generatoritem-\(nextTitleItem)"
            }
            defer { nextClipItem += 1 }
            return "clipitem-\(nextClipItem)"
        }

        var videoTracks: [XMEMLTrack] = []
        var audioTracks: [XMEMLTrack] = []
        // XMEML video tracks stack bottom-up, so emit the model's top-first list in reverse.
        // Audio tracks keep the project's order; only the video stack is flipped.
        let orderedDrafts = Array(tracks.filter { !$0.isAudio }.reversed()) + tracks.filter { $0.isAudio }
        for draft in orderedDrafts {
            var items: [XMEMLItem] = []
            for clip in draft.clips {
                if let text = clip.text {
                    let outFrames = clip.sourceEnd
                    items.append(
                        .title(
                            XMEMLTitleItem(
                                id: itemID(text: true),
                                name: clip.name,
                                enabled: clip.enabled,
                                durationFrames: max(totalFrames, outFrames),
                                inFrames: clip.sourceStart,
                                outFrames: outFrames,
                                startFrames: clip.destStart,
                                endFrames: clip.destEnd,
                                text: text
                            )
                        )
                    )
                    continue
                }
                let fileResource = try file(for: clip, isAudio: draft.isAudio)
                let destFrames = clip.destEnd - clip.destStart
                let clipDuration: Int64
                if clip.isStill {
                    clipDuration = max(clip.sourceEnd, destFrames)
                } else {
                    clipDuration = fileResource.duration
                }
                items.append(
                    .asset(
                        XMEMLAssetItem(
                            id: itemID(text: false),
                            isAudio: draft.isAudio,
                            name: clip.name,
                            enabled: clip.enabled,
                            durationFrames: clipDuration,
                            inFrames: clip.sourceStart,
                            outFrames: clip.sourceEnd,
                            startFrames: clip.destStart,
                            endFrames: clip.destEnd,
                            fileID: fileResource.id,
                            isStill: clip.isStill,
                            speed: clip.speed
                        )
                    )
                )
            }
            let track = XMEMLTrack(enabled: draft.enabled, locked: draft.locked, items: items)
            if draft.isAudio {
                audioTracks.append(track)
            } else {
                videoTracks.append(track)
            }
        }
        return XMEMLPlan(durationFrames: totalFrames, videoTracks: videoTracks, audioTracks: audioTracks, files: files)
    }
}

// MARK: - Rendering

private extension XMEMLExporter {
    static func render(
        plan: XMEMLPlan,
        sequence: Sequence,
        rate: (timebase: Int, ntsc: Bool)
    ) -> String {
        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append("<!DOCTYPE xmeml>")
        lines.append("<xmeml version=\"\(version)\">")
        lines.append("    <sequence id=\"sequence-1\">")
        lines.append("        <name>\(InterchangeXMLEscaping.text(sequence.name))</name>")
        lines.append("        <duration>\(plan.durationFrames)</duration>")
        lines.append(contentsOf: rateLines(rate, indent: "        "))
        lines.append("        <media>")
        lines.append("            <video>")
        lines.append("                <format>")
        lines.append("                    <samplecharacteristics>")
        lines.append("                        <width>\(frameWidth)</width>")
        lines.append("                        <height>\(frameHeight)</height>")
        lines.append("                        <anamorphic>FALSE</anamorphic>")
        lines.append("                        <pixelaspectratio>square</pixelaspectratio>")
        lines.append("                        <fielddominance>none</fielddominance>")
        lines.append(contentsOf: rateLines(rate, indent: "                        "))
        lines.append("                        <colordepth>24</colordepth>")
        lines.append("                    </samplecharacteristics>")
        lines.append("                </format>")

        var emittedFiles: Set<String> = []
        for track in plan.videoTracks {
            lines.append(contentsOf: renderTrack(track, plan: plan, rate: rate, emittedFiles: &emittedFiles))
        }
        lines.append("            </video>")
        lines.append("            <audio>")
        lines.append("                <format>")
        lines.append("                    <samplecharacteristics>")
        lines.append("                        <depth>\(audioBitDepth)</depth>")
        lines.append("                        <samplerate>\(audioSampleRate)</samplerate>")
        lines.append("                    </samplecharacteristics>")
        lines.append("                </format>")
        lines.append("                <outputs>")
        lines.append("                    <group>")
        lines.append("                        <index>1</index>")
        lines.append("                        <numchannels>2</numchannels>")
        lines.append("                        <downmix>0</downmix>")
        lines.append("                        <channel>")
        lines.append("                            <index>1</index>")
        lines.append("                        </channel>")
        lines.append("                        <channel>")
        lines.append("                            <index>2</index>")
        lines.append("                        </channel>")
        lines.append("                    </group>")
        lines.append("                </outputs>")
        for track in plan.audioTracks {
            lines.append(contentsOf: renderTrack(track, plan: plan, rate: rate, emittedFiles: &emittedFiles))
        }
        lines.append("            </audio>")
        lines.append("        </media>")
        lines.append("    </sequence>")
        lines.append("</xmeml>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func rateLines(_ rate: (timebase: Int, ntsc: Bool), indent: String) -> [String] {
        [
            "\(indent)<rate>",
            "\(indent)    <ntsc>\(rate.ntsc ? "TRUE" : "FALSE")</ntsc>",
            "\(indent)    <timebase>\(rate.timebase)</timebase>",
            "\(indent)</rate>"
        ]
    }

    static func renderTrack(
        _ track: XMEMLTrack,
        plan: XMEMLPlan,
        rate: (timebase: Int, ntsc: Bool),
        emittedFiles: inout Set<String>
    ) -> [String] {
        var lines: [String] = []
        lines.append("                <track>")
        for item in track.items {
            switch item {
            case .asset(let assetItem):
                let defineFile = emittedFiles.insert(assetItem.fileID).inserted
                let file = plan.files.values.first { $0.id == assetItem.fileID }
                lines.append(contentsOf: renderAssetItem(assetItem, file: file, defineFile: defineFile, rate: rate))
            case .title(let titleItem):
                lines.append(contentsOf: renderTitleItem(titleItem, rate: rate))
            }
        }
        lines.append("                    <enabled>\(track.enabled ? "TRUE" : "FALSE")</enabled>")
        lines.append("                    <locked>\(track.locked ? "TRUE" : "FALSE")</locked>")
        lines.append("                </track>")
        return lines
    }

    static func renderAssetItem(
        _ item: XMEMLAssetItem,
        file: XMEMLFile?,
        defineFile: Bool,
        rate: (timebase: Int, ntsc: Bool)
    ) -> [String] {
        let base = "                    "
        let child = base + "    "
        let grandchild = child + "    "
        let mediaType = item.isAudio ? "audio" : "video"
        var lines: [String] = []
        lines.append("\(base)<clipitem id=\"\(item.id)\">")
        lines.append("\(child)<name>\(InterchangeXMLEscaping.text(item.name))</name>")
        lines.append("\(child)<enabled>\(item.enabled ? "TRUE" : "FALSE")</enabled>")
        lines.append("\(child)<duration>\(item.durationFrames)</duration>")
        lines.append(contentsOf: rateLines(rate, indent: child))
        lines.append("\(child)<start>\(item.startFrames)</start>")
        lines.append("\(child)<end>\(item.endFrames)</end>")
        lines.append("\(child)<in>\(item.inFrames)</in>")
        lines.append("\(child)<out>\(item.outFrames)</out>")
        if item.isStill {
            lines.append("\(child)<stillframe>TRUE</stillframe>")
        }
        if defineFile, let file {
            lines.append("\(child)<file id=\"\(file.id)\">")
            lines.append("\(grandchild)<name>\(InterchangeXMLEscaping.text(file.name))</name>")
            let pathURL = InterchangeXMLEscaping.xmemlPathURL(forPath: file.path)
            lines.append("\(grandchild)<pathurl>\(InterchangeXMLEscaping.text(pathURL))</pathurl>")
            lines.append(contentsOf: rateLines(rate, indent: grandchild))
            lines.append("\(grandchild)<duration>\(file.duration)</duration>")
            lines.append("\(grandchild)<media>")
            let mediaIndent = grandchild + "    "
            let mediaChild = mediaIndent + "    "
            let mediaGrandchild = mediaChild + "    "
            lines.append("\(mediaIndent)<\(mediaType)>")
            if file.isStill {
                lines.append("\(mediaChild)<duration>\(file.duration)</duration>")
                lines.append("\(mediaChild)<stillframe>TRUE</stillframe>")
            }
            lines.append("\(mediaChild)<samplecharacteristics>")
            if file.isAudio {
                lines.append("\(mediaGrandchild)<depth>\(audioBitDepth)</depth>")
                lines.append("\(mediaGrandchild)<samplerate>\(audioSampleRate)</samplerate>")
            } else {
                lines.append("\(mediaGrandchild)<width>\(frameWidth)</width>")
                lines.append("\(mediaGrandchild)<height>\(frameHeight)</height>")
                lines.append(contentsOf: rateLines(rate, indent: mediaGrandchild))
            }
            lines.append("\(mediaChild)</samplecharacteristics>")
            if file.isAudio {
                lines.append("\(mediaChild)<channelcount>2</channelcount>")
            }
            lines.append("\(mediaIndent)</\(mediaType)>")
            lines.append("\(grandchild)</media>")
            lines.append("\(child)</file>")
        } else {
            lines.append("\(child)<file id=\"\(item.fileID)\"/>")
        }
        lines.append("\(child)<sourcetrack>")
        lines.append("\(grandchild)<mediatype>\(mediaType)</mediatype>")
        lines.append("\(grandchild)<trackindex>1</trackindex>")
        lines.append("\(child)</sourcetrack>")
        if let speed = item.speed {
            lines.append(contentsOf: renderSpeedFilter(speed, mediaType: mediaType, indent: child))
        }
        lines.append("\(base)</clipitem>")
        return lines
    }

    static func renderSpeedFilter(_ speed: XMEMLSpeed, mediaType: String, indent: String) -> [String] {
        let child = indent + "    "
        let grandchild = child + "    "
        let deep = grandchild + "    "
        return [
            "\(indent)<filter>",
            "\(child)<effect>",
            "\(grandchild)<name>Time Remap</name>",
            "\(grandchild)<effectid>timeremap</effectid>",
            "\(grandchild)<effectcategory>motion</effectcategory>",
            "\(grandchild)<effecttype>motion</effecttype>",
            "\(grandchild)<mediatype>\(mediaType)</mediatype>",
            "\(grandchild)<parameter>",
            "\(deep)<parameterid>speed</parameterid>",
            "\(deep)<name>Speed</name>",
            "\(deep)<value>\(speed.percent)</value>",
            "\(grandchild)</parameter>",
            "\(grandchild)<parameter>",
            "\(deep)<parameterid>graphdict</parameterid>",
            "\(deep)<name>Time Remap</name>",
            "\(deep)<keyframe>",
            "\(deep)    <when>0</when>",
            "\(deep)    <value>\(speed.sourceIn)</value>",
            "\(deep)</keyframe>",
            "\(deep)<keyframe>",
            "\(deep)    <when>\(speed.destFrames)</when>",
            "\(deep)    <value>\(speed.sourceOut)</value>",
            "\(deep)</keyframe>",
            "\(grandchild)</parameter>",
            "\(child)</effect>",
            "\(indent)</filter>"
        ]
    }

    static func renderTitleItem(_ item: XMEMLTitleItem, rate: (timebase: Int, ntsc: Bool)) -> [String] {
        let base = "                    "
        let child = base + "    "
        let grandchild = child + "    "
        let deep = grandchild + "    "
        let deepChild = deep + "    "
        let text = item.text
        let points = max(1, Int((text.fontSize * Double(frameHeight)).rounded()))
        let alignment: Int
        switch text.alignment {
        case .left: alignment = 1
        case .center: alignment = 2
        case .right: alignment = 3
        }
        // FCP 7's Text generator uses carriage returns as line separators.
        let normalized = text.content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r")
        var lines: [String] = []
        lines.append("\(base)<generatoritem id=\"\(item.id)\">")
        lines.append("\(child)<name>\(InterchangeXMLEscaping.text(item.name))</name>")
        lines.append("\(child)<duration>\(item.durationFrames)</duration>")
        lines.append(contentsOf: rateLines(rate, indent: child))
        lines.append("\(child)<in>\(item.inFrames)</in>")
        lines.append("\(child)<out>\(item.outFrames)</out>")
        lines.append("\(child)<start>\(item.startFrames)</start>")
        lines.append("\(child)<end>\(item.endFrames)</end>")
        lines.append("\(child)<enabled>\(item.enabled ? "TRUE" : "FALSE")</enabled>")
        lines.append("\(child)<anamorphic>FALSE</anamorphic>")
        lines.append("\(child)<alphatype>black</alphatype>")
        lines.append("\(child)<effect>")
        lines.append("\(grandchild)<name>Text</name>")
        lines.append("\(grandchild)<effectid>Text</effectid>")
        lines.append("\(grandchild)<effectcategory>Text</effectcategory>")
        lines.append("\(grandchild)<effecttype>generator</effecttype>")
        lines.append("\(grandchild)<mediatype>video</mediatype>")
        let textValue = InterchangeXMLEscaping.text(normalized)
        lines.append(contentsOf: parameter("str", name: "Text", indent: grandchild) {
            ["\(deep)<value>\(textValue)</value>"]
        })
        lines.append(contentsOf: parameter("fontname", name: "Font", indent: grandchild) {
            ["\(deep)<value>\(InterchangeXMLEscaping.text(text.fontName ?? "Helvetica"))</value>"]
        })
        lines.append(contentsOf: parameter("fontsize", name: "Size", indent: grandchild) {
            [
                "\(deep)<valuemin>0</valuemin>",
                "\(deep)<valuemax>1000</valuemax>",
                "\(deep)<value>\(points)</value>"
            ]
        })
        lines.append(contentsOf: parameter("fontstyle", name: "Style", indent: grandchild) {
            ["\(deep)<valuemin>1</valuemin>", "\(deep)<valuemax>4</valuemax>", "\(deep)<value>1</value>"]
        })
        lines.append(contentsOf: parameter("fontalign", name: "Alignment", indent: grandchild) {
            ["\(deep)<valuemin>1</valuemin>", "\(deep)<valuemax>3</valuemax>", "\(deep)<value>\(alignment)</value>"]
        })
        let red = Int((text.color.red * 255).rounded())
        let green = Int((text.color.green * 255).rounded())
        let blue = Int((text.color.blue * 255).rounded())
        lines.append(contentsOf: parameter("fontcolor", name: "Font Color", indent: grandchild) {
            [
                "\(deep)<value>",
                "\(deepChild)<alpha>255</alpha>",
                "\(deepChild)<red>\(red)</red>",
                "\(deepChild)<green>\(green)</green>",
                "\(deepChild)<blue>\(blue)</blue>",
                "\(deep)</value>"
            ]
        })
        lines.append(contentsOf: parameter("origin", name: "Origin", indent: grandchild) {
            [
                "\(deep)<value>",
                "\(deepChild)<horiz>0</horiz>",
                "\(deepChild)<vert>0.34375</vert>",
                "\(deep)</value>"
            ]
        })
        lines.append("\(child)</effect>")
        lines.append("\(child)<sourcetrack>")
        lines.append("\(grandchild)<mediatype>video</mediatype>")
        lines.append("\(child)</sourcetrack>")
        lines.append("\(base)</generatoritem>")
        return lines
    }

    /// Builds a `<parameter>` block whose value body is supplied by `valueLines`.
    static func parameter(
        _ identifier: String,
        name: String,
        indent: String,
        valueLines: () -> [String]
    ) -> [String] {
        let child = indent + "    "
        var lines: [String] = []
        lines.append("\(indent)<parameter>")
        lines.append("\(child)<parameterid>\(identifier)</parameterid>")
        lines.append("\(child)<name>\(name)</name>")
        lines.append(contentsOf: valueLines())
        lines.append("\(indent)</parameter>")
        return lines
    }
}

// swiftlint:enable file_length function_body_length cyclomatic_complexity
