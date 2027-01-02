// swiftlint:disable file_length type_body_length function_body_length
import Foundation
import Testing
import TimelineCore
@testable import Interchange

private func rt(_ num: Int64, _ den: Int64 = 1) -> RationalTime {
    (try? RationalTime(num: num, den: den)) ?? .zero
}

private func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: rt(start), end: rt(end))
}

private struct XMLFixture {
    let project: Project
    let rootID: SequenceID
    let childID: SequenceID
    let assetA: AssetID
    let assetB: AssetID
    let assetStill: AssetID
    let assetMusic: AssetID
    let assetVoice: AssetID
    let assetChild: AssetID
    let assetPaths: [AssetID: String]
    let assetDurations: [AssetID: RationalTime]
}

/// A 29.97 fps project with trimmed/speed-changed video, a gap, a title with
/// styling and markup characters, a still overlay, a music track and a muted
/// voice track. Whole-second ranges exercise rounding onto the frame grid.
private func makeXMLFixture() throws -> XMLFixture {
    let assetA = AssetID()
    let assetB = AssetID()
    let assetStill = AssetID()
    let assetMusic = AssetID()
    let assetVoice = AssetID()
    let assetChild = AssetID()
    let childID = SequenceID()

    let childClip = try Clip(
        assetID: assetChild,
        sourceRange: try range(0, 2),
        destRange: try range(0, 2)
    )
    let child = try Sequence(
        id: childID,
        name: "Child",
        frameRate: rt(30000, 1001),
        tracks: [try Track(kind: .video, name: "V1", clips: [childClip])]
    )

    let clipA = try Clip(
        assetID: assetA,
        sourceRange: try range(2, 6),
        destRange: try range(0, 4),
        transform: ClipTransform(
            positionX: 0.1,
            positionY: -0.05,
            scale: 1.5,
            rotationDegrees: 15,
            opacity: 0.8
        ),
        blendMode: .screen
    )
    // 2x speed: 8s of media occupies 4s on the timeline.
    let clipB = try Clip(
        assetID: assetB,
        sourceRange: try range(0, 8),
        destRange: try range(4, 8),
        speed: try ClipSpeed(num: 2, den: 1)
    )
    let clipC = try Clip(
        assetID: assetB,
        sourceRange: try range(0, 1),
        destRange: try range(10, 11)
    )
    let mainTrack = try Track(
        kind: .video,
        name: "Main",
        clips: [clipA, clipB, clipC]
    )

    let text = try ClipText(
        content: "标题 & <Review> \"ok\"",
        fontName: "PingFang SC",
        fontSize: 0.12,
        color: try ClipColorRGB(red: 1, green: 0.9, blue: 0.2),
        alignment: .left,
        strokeWidth: 0.02,
        strokeColor: try ClipColorRGB(red: 1, green: 1, blue: 1),
        backgroundColor: try ClipColorRGB(red: 0.2, green: 0.3, blue: 0.4),
        backgroundOpacity: 0.5
    )
    let textClip = try Clip(
        assetID: AssetID(),
        sourceKind: .text,
        text: text,
        sourceRange: try range(0, 2),
        destRange: try range(1, 3)
    )
    let stillClip = try Clip(
        assetID: assetStill,
        sourceKind: .image,
        sourceRange: try range(0, 2),
        destRange: try range(5, 7)
    )
    let overlayTrack = try Track(
        kind: .video,
        name: "Titles",
        clips: [textClip, stillClip]
    )

    let musicClip = try Clip(
        assetID: assetMusic,
        sourceRange: try range(1, 5),
        destRange: try range(0, 4)
    )
    let musicTrack = try Track(kind: .audio, name: "Music", clips: [musicClip])
    let voiceClip = try Clip(
        assetID: assetVoice,
        sourceRange: try range(0, 2),
        destRange: try range(1, 3)
    )
    let voiceTrack = try Track(kind: .audio, name: "Voice", isMuted: true, clips: [voiceClip])

    let root = try Sequence(
        id: SequenceID(),
        name: "Main & <Cut>",
        frameRate: rt(30000, 1001),
        tracks: [overlayTrack, mainTrack, musicTrack, voiceTrack],
        markers: [
            Marker(time: rt(1), name: "intro", color: .blue),
            Marker(time: rt(5), name: "peak & <check>", color: .orange)
        ]
    )
    let project = try Project(frameRate: rt(30000, 1001), sequences: [root, child])
    return XMLFixture(
        project: project,
        rootID: root.id,
        childID: childID,
        assetA: assetA,
        assetB: assetB,
        assetStill: assetStill,
        assetMusic: assetMusic,
        assetVoice: assetVoice,
        assetChild: assetChild,
        assetPaths: [
            assetA: "/Users/test/Media/a.mov",
            assetB: "/Users/test/Media/voice & <take>.mov",
            assetStill: "/Users/test/Media/still.png",
            assetMusic: "/Users/test/Media/music.wav",
            assetVoice: "/Users/test/Media/voice.wav",
            assetChild: "/Users/test/Media/child.mov"
        ],
        assetDurations: [
            assetA: rt(10),
            assetB: rt(12),
            assetStill: rt(5),
            assetMusic: rt(20),
            assetVoice: rt(8),
            assetChild: rt(2)
        ]
    )
}

// MARK: - XML helpers

private func parseXML(_ data: Data) throws -> XMLElement {
    let document = try XMLDocument(data: data, options: [])
    return try #require(document.rootElement())
}

private func children(_ node: XMLNode, _ name: String? = nil) -> [XMLElement] {
    (node.children ?? [])
        .compactMap { $0 as? XMLElement }
        .filter { name == nil || $0.name == name }
}

private func child(_ node: XMLNode, _ name: String) -> XMLElement? {
    children(node, name).first
}

private func attr(_ element: XMLElement?, _ name: String) -> String? {
    element?.attribute(forName: name)?.stringValue
}

private func text(_ element: XMLElement?) -> String? {
    element?.stringValue
}

private func byName(_ elements: [XMLElement]) -> [String: XMLElement] {
    var result: [String: XMLElement] = [:]
    for element in elements {
        if let name = attr(element, "name") {
            result[name] = element
        }
    }
    return result
}

private func rateValues(_ node: XMLNode?) throws -> (ntsc: String?, timebase: String?) {
    let element = try #require(node)
    let rate = try #require(child(element, "rate"))
    return (text(child(rate, "ntsc")), text(child(rate, "timebase")))
}

// MARK: - FCPXML

@Suite("FCPXML export")
struct FCPXMLExporterTests {
    @Test("writes resources, 29.97 frame grid, spine, connected clips, title, speed, and markers")
    func structure() throws {
        let fixture = try makeXMLFixture()
        let data = try FCPXMLExporter.export(
            project: fixture.project,
            sequenceID: fixture.rootID,
            assetPaths: fixture.assetPaths,
            assetDurations: fixture.assetDurations
        )
        let raw = try #require(String(data: data, encoding: .utf8))
        #expect(raw.hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE fcpxml>\n"))
        let root = try parseXML(data)
        #expect(root.name == "fcpxml")
        #expect(attr(root, "version") == "1.9")

        // Resources: one 1920x1080 format at 30000/1001, five assets, one title generator.
        let resources = try #require(child(root, "resources"))
        let formats = children(resources, "format")
        #expect(formats.count == 1)
        let format = try #require(formats.first)
        #expect(attr(format, "id") == "r1")
        #expect(attr(format, "frameDuration") == "1001/30000s")
        #expect(attr(format, "width") == "1920")
        #expect(attr(format, "height") == "1080")

        let assets = children(resources, "asset")
        #expect(assets.count == 5)
        let namedAssets = byName(assets)
        let assetA = try #require(namedAssets["a.mov"])
        #expect(attr(assetA, "id") == "r3")
        #expect(attr(assetA, "uid") == "mnle.\(fixture.assetA.rawValue.uuidString.lowercased())")
        #expect(attr(assetA, "start") == "0s")
        // 10s requested, 180 frames used; the supplied duration wins: 300 frames.
        #expect(attr(assetA, "duration") == "1001/100s")
        #expect(attr(assetA, "hasVideo") == "1")
        #expect(attr(assetA, "hasAudio") == "1")
        #expect(attr(assetA, "format") == "r1")
        #expect(attr(assetA, "audioSources") == "1")
        #expect(attr(assetA, "audioChannels") == "2")
        #expect(attr(assetA, "audioRate") == "48000")
        #expect(attr(child(assetA, "media-rep"), "src") == "file:///Users/test/Media/a.mov")
        #expect(attr(child(assetA, "media-rep"), "kind") == "original-media")

        let assetB = try #require(namedAssets["voice & <take>.mov"])
        #expect(attr(assetB, "duration") == "3003/250s")
        #expect(attr(assetB, "hasVideo") == "1")
        #expect(attr(assetB, "hasAudio") == "1")
        let srcB = try #require(attr(child(assetB, "media-rep"), "src"))
        #expect(srcB.hasPrefix("file:///Users/test/Media/voice%20"))
        #expect(srcB.hasSuffix("%3Ctake%3E.mov"))

        let stillAsset = try #require(namedAssets["still.png"])
        #expect(attr(stillAsset, "hasVideo") == "1")
        #expect(attr(stillAsset, "hasAudio") == "0")
        #expect(attr(stillAsset, "format") == nil)
        #expect(attr(stillAsset, "duration") == "1001/200s")

        let musicAsset = try #require(namedAssets["music.wav"])
        #expect(attr(musicAsset, "hasVideo") == "0")
        #expect(attr(musicAsset, "hasAudio") == "1")
        #expect(attr(musicAsset, "duration") == "599599/30000s")
        #expect(attr(musicAsset, "format") == nil)

        let voiceAsset = try #require(namedAssets["voice.wav"])
        #expect(attr(voiceAsset, "hasVideo") == "0")
        #expect(attr(voiceAsset, "hasAudio") == "1")
        #expect(attr(voiceAsset, "duration") == "1001/125s")
        #expect(attr(child(voiceAsset, "media-rep"), "src") == "file:///Users/test/Media/voice.wav")

        let effect = try #require(child(resources, "effect"))
        #expect(attr(effect, "name") == "Basic Title")
        #expect(attr(effect, "id") == "r7")
        #expect(attr(effect, "uid") == FCPXMLExporter.titleGeneratorUID)

        // Library > event > project > sequence.
        let library = try #require(child(root, "library"))
        let event = try #require(child(library, "event"))
        #expect(attr(event, "name") == "Main & <Cut>")
        let projectElement = try #require(child(event, "project"))
        #expect(attr(projectElement, "name") == "Main & <Cut>")
        let sequence = try #require(child(projectElement, "sequence"))
        #expect(attr(sequence, "format") == "r1")
        #expect(attr(sequence, "duration") == "11011/1000s")
        #expect(attr(sequence, "tcStart") == "0s")
        #expect(attr(sequence, "tcFormat") == "DF")
        #expect(attr(sequence, "audioLayout") == "stereo")
        #expect(attr(sequence, "audioRate") == "48k")

        // Spine: clipA [0,4s), clipB [4s,8s), explicit gap [8s,10s), clipC [10s,11s).
        let spine = try #require(child(sequence, "spine"))
        let spineItems = children(spine)
        #expect(spineItems.map { $0.name ?? "" } == ["asset-clip", "asset-clip", "gap", "asset-clip"])
        #expect(spineItems.map { attr($0, "name") ?? "" }
            == ["a.mov", "voice & <take>.mov", "Gap", "voice & <take>.mov"])

        // clipA: trimmed 2s..6s source, placed at 0..4s, transformed and blended.
        let clipA = spineItems[0]
        #expect(attr(clipA, "ref") == attr(assetA, "id"))
        #expect(attr(clipA, "offset") == "0s")
        #expect(attr(clipA, "start") == "1001/500s")
        #expect(attr(clipA, "duration") == "1001/250s")
        #expect(attr(clipA, "lane") == nil)
        #expect(attr(clipA, "srcEnable") == nil)
        #expect(attr(clipA, "enabled") == nil)
        let conformA = try #require(child(clipA, "adjust-conform"))
        #expect(attr(conformA, "type") == "fit")
        let transformA = try #require(child(clipA, "adjust-transform"))
        // 0.1 of frame width = 17.778% of frame height; model Y is down, FCP Y is up.
        #expect(attr(transformA, "position") == "17.778 5")
        #expect(attr(transformA, "scale") == "1.5 1.5")
        #expect(attr(transformA, "rotation") == "-15")
        let blendA = try #require(child(clipA, "adjust-blend"))
        #expect(attr(blendA, "amount") == "0.8")
        #expect(attr(blendA, "mode") == "10")

        // Title clips are emitted as titles with text and style, never dropped.
        let titles = children(clipA, "title")
        #expect(titles.count == 1)
        let title = try #require(titles.first)
        #expect(attr(title, "ref") == attr(effect, "id"))
        #expect(attr(title, "lane") == "1")
        #expect(attr(title, "offset") == "3003/1000s")
        #expect(attr(title, "name") == "标题 & <Review> \"ok\"")
        #expect(attr(title, "start") == "0s")
        #expect(attr(title, "duration") == "1001/500s")
        #expect(attr(title, "role") == "titles")
        let textContainer = try #require(child(title, "text"))
        let inlineStyle = try #require(child(textContainer, "text-style"))
        #expect(attr(inlineStyle, "ref") == "ts0")
        #expect(text(inlineStyle) == "标题 & <Review> \"ok\"")
        let styleDef = try #require(child(title, "text-style-def"))
        #expect(attr(styleDef, "id") == "ts0")
        let style = try #require(child(styleDef, "text-style"))
        #expect(attr(style, "font") == "PingFang SC")
        #expect(attr(style, "fontSize") == "130")
        #expect(attr(style, "fontFace") == "Regular")
        #expect(attr(style, "fontColor") == "1 0.9 0.2 1")
        #expect(attr(style, "alignment") == "left")
        #expect(attr(style, "strokeColor") == "1 1 1 1")
        #expect(attr(style, "strokeWidth") == "21.6")
        #expect(attr(style, "backgroundColor") == "0.2 0.3 0.4 0.5")

        // Audio tracks are anchored below the primary clip that hosts them.
        let connectedAudio = children(clipA, "asset-clip")
        #expect(connectedAudio.map { attr($0, "name") ?? "" } == ["music.wav", "voice.wav"])
        let music = connectedAudio[0]
        #expect(attr(music, "ref") == attr(musicAsset, "id"))
        #expect(attr(music, "lane") == "-1")
        #expect(attr(music, "offset") == "1001/500s")
        #expect(attr(music, "start") == "1001/1000s")
        #expect(attr(music, "duration") == "1001/250s")
        #expect(attr(music, "srcEnable") == "audio")
        #expect(attr(music, "enabled") == nil)
        let voice = connectedAudio[1]
        #expect(attr(voice, "ref") == attr(voiceAsset, "id"))
        #expect(attr(voice, "lane") == "-2")
        #expect(attr(voice, "offset") == "3003/1000s")
        #expect(attr(voice, "start") == "0s")
        #expect(attr(voice, "duration") == "1001/500s")
        #expect(attr(voice, "srcEnable") == "audio")
        #expect(attr(voice, "enabled") == "0")

        // Markers attach to the spine element that covers them.
        let markerA = try #require(child(clipA, "marker"))
        #expect(attr(markerA, "start") == "3003/1000s")
        #expect(attr(markerA, "duration") == "0s")
        #expect(attr(markerA, "value") == "intro")

        // clipB: 2x speed becomes a timeMap from 4s timeline to 8s source.
        let clipB = spineItems[1]
        #expect(attr(clipB, "ref") == attr(assetB, "id"))
        #expect(attr(clipB, "offset") == "1001/250s")
        #expect(attr(clipB, "start") == "0s")
        #expect(attr(clipB, "duration") == "1001/250s")
        let timeMap = try #require(child(clipB, "timeMap"))
        let timepts = children(timeMap, "timept")
        #expect(timepts.count == 2)
        #expect(attr(timepts[0], "time") == "0s")
        #expect(attr(timepts[0], "value") == "0s")
        #expect(attr(timepts[0], "interp") == "linear")
        #expect(attr(timepts[1], "time") == "1001/250s")
        #expect(attr(timepts[1], "value") == "1001/125s")
        #expect(attr(timepts[1], "interp") == "linear")
        // No transform/blend attributes leak when the clip is identity.
        #expect(child(clipB, "adjust-transform") == nil)
        #expect(child(clipB, "adjust-blend") == nil)
        // The still overlay is anchored inside clipB: 5s - 4s = 1s at source time 0.
        let stillClip = try #require(child(clipB, "asset-clip"))
        #expect(attr(stillClip, "ref") == attr(stillAsset, "id"))
        #expect(attr(stillClip, "lane") == "1")
        #expect(attr(stillClip, "offset") == "1001/1000s")
        #expect(attr(stillClip, "name") == "still.png")
        #expect(attr(stillClip, "start") == "0s")
        #expect(attr(stillClip, "duration") == "1001/500s")
        #expect(attr(stillClip, "srcEnable") == "video")
        let markerB = try #require(child(clipB, "marker"))
        #expect(attr(markerB, "start") == "1001/1000s")
        #expect(attr(markerB, "value") == "peak & <check>")

        let gap = spineItems[2]
        #expect(attr(gap, "offset") == "1001/125s")
        #expect(attr(gap, "start") == "0s")
        #expect(attr(gap, "duration") == "1001/500s")

        let clipC = spineItems[3]
        #expect(attr(clipC, "offset") == "1001/100s")
        #expect(attr(clipC, "start") == "0s")
        #expect(attr(clipC, "duration") == "1001/1000s")
        #expect(child(clipC, "adjust-conform") != nil)
        #expect(child(clipC, "adjust-transform") == nil)
    }

    @Test("escapes XML metacharacters in attributes, text, and file URLs")
    func escaping() throws {
        let fixture = try makeXMLFixture()
        let data = try FCPXMLExporter.export(
            project: fixture.project,
            sequenceID: fixture.rootID,
            assetPaths: fixture.assetPaths,
            assetDurations: fixture.assetDurations
        )
        let raw = try #require(String(data: data, encoding: .utf8))
        #expect(raw.contains("name=\"Main &amp; &lt;Cut&gt;\""))
        #expect(raw.contains("name=\"voice &amp; &lt;take&gt;.mov\""))
        #expect(raw.contains("name=\"标题 &amp; &lt;Review&gt; &quot;ok&quot;\""))
        #expect(raw.contains("<text-style ref=\"ts0\">标题 &amp; &lt;Review&gt; \"ok\"</text-style>"))
        #expect(raw.contains("value=\"peak &amp; &lt;check&gt;\""))
        #expect(raw.contains("src=\"file:///Users/test/Media/voice%20&amp;%20%3Ctake%3E.mov\""))
        // Raw XML never contains unescaped markup from names or marker values.
        #expect(!raw.contains("<take>"))
        #expect(!raw.contains("<Review>"))
        #expect(!raw.contains("<check>"))

        // The same document still parses back to the original logical values.
        let root = try parseXML(data)
        let assets = children(try #require(child(root, "resources")), "asset")
        #expect(byName(assets)["voice & <take>.mov"] != nil)
        let library = try #require(child(root, "library"))
        let event = try #require(child(library, "event"))
        let projectElement = try #require(child(event, "project"))
        let sequence = try #require(child(projectElement, "sequence"))
        let spine = try #require(child(sequence, "spine"))
        let firstClip = try #require(children(spine).first)
        let title = try #require(child(firstClip, "title"))
        #expect(attr(title, "name") == "标题 & <Review> \"ok\"")
    }

    @Test("exports an audio-only sequence with a gap storyline and rejects unrepresentable clips")
    func edgeCases() throws {
        let audioAsset = AssetID()
        let clip = try Clip(
            assetID: audioAsset,
            sourceRange: try range(0, 2),
            destRange: try range(0, 2)
        )
        let track = try Track(kind: .audio, name: "A1", clips: [clip])
        let sequence = try Sequence(
            id: SequenceID(),
            name: "Audio Only",
            frameRate: rt(25),
            tracks: [track]
        )
        let project = try Project(frameRate: rt(25), sequences: [sequence])
        let data = try FCPXMLExporter.export(
            project: project,
            assetPaths: [audioAsset: "/media/voice.wav"],
            assetDurations: [audioAsset: rt(10)]
        )
        let root = try parseXML(data)
        let library = try #require(child(root, "library"))
        let event = try #require(child(library, "event"))
        let projectElement = try #require(child(event, "project"))
        let sequenceElement = try #require(child(projectElement, "sequence"))
        #expect(attr(sequenceElement, "duration") == "2s")
        #expect(attr(sequenceElement, "tcFormat") == "NDF")
        let spine = try #require(child(sequenceElement, "spine"))
        let gap = try #require(child(spine, "gap"))
        #expect(attr(gap, "offset") == "0s")
        #expect(attr(gap, "duration") == "2s")
        let anchored = try #require(child(gap, "asset-clip"))
        #expect(attr(anchored, "lane") == "-1")
        #expect(attr(anchored, "srcEnable") == "audio")
        #expect(attr(anchored, "offset") == "0s")
        #expect(attr(anchored, "start") == "0s")
        #expect(attr(anchored, "duration") == "2s")
        let resources = try #require(child(root, "resources"))
        let format = try #require(child(resources, "format"))
        #expect(attr(format, "frameDuration") == "1/25s")

        // Missing asset path is an explicit error.
        #expect(throws: InterchangeXMLExportError.missingAssetPath(audioAsset)) {
            _ = try FCPXMLExporter.export(project: project)
        }

        // Nested sequence clips cannot be flattened and are rejected by id.
        let innerClip = try Clip(
            assetID: AssetID(),
            sourceRange: try range(0, 2),
            destRange: try range(0, 2)
        )
        let childSequence = try Sequence(
            id: SequenceID(),
            name: "Inner",
            frameRate: rt(25),
            tracks: [try Track(kind: .video, name: "V1", clips: [innerClip])]
        )
        let nestedClip = try Clip(
            assetID: AssetID(),
            sourceKind: .sequence,
            nestedSequenceID: childSequence.id,
            sourceRange: try range(0, 1),
            destRange: try range(2, 3)
        )
        let nestedTrack = try Track(kind: .video, name: "V1", clips: [nestedClip])
        let nestedSequence = try Sequence(
            id: SequenceID(),
            name: "Outer",
            frameRate: rt(25),
            tracks: [nestedTrack]
        )
        let nestedProject = try Project(frameRate: rt(25), sequences: [nestedSequence, childSequence])
        #expect {
            _ = try FCPXMLExporter.export(project: nestedProject)
        } throws: { error in
            guard case let InterchangeXMLExportError.unrepresentableClip(clipID, reason) = error else {
                return false
            }
            return clipID == nestedClip.id && !reason.isEmpty
        }
    }

    @Test("selects the first sequence by default and throws for unknown sequence IDs")
    func sequenceSelection() throws {
        let fixture = try makeXMLFixture()
        let data = try FCPXMLExporter.export(
            project: fixture.project,
            assetPaths: fixture.assetPaths,
            assetDurations: fixture.assetDurations
        )
        let root = try parseXML(data)
        let library = try #require(child(root, "library"))
        let event = try #require(child(library, "event"))
        let projectElement = try #require(child(event, "project"))
        #expect(attr(projectElement, "name") == "Main & <Cut>")
        #expect(throws: InterchangeXMLExportError.sequenceNotFound) {
            _ = try FCPXMLExporter.export(
                project: fixture.project,
                sequenceID: SequenceID()
            )
        }
    }
}

// MARK: - XMEML

@Suite("XMEML export")
struct XMEMLExporterTests {
    @Test("writes XMEML v5 sequence, media tracks, clip timing, files, titles, and speed remap")
    func structure() throws {
        let fixture = try makeXMLFixture()
        let data = try XMEMLExporter.export(
            project: fixture.project,
            sequenceID: fixture.rootID,
            assetPaths: fixture.assetPaths,
            assetDurations: fixture.assetDurations
        )
        let raw = try #require(String(data: data, encoding: .utf8))
        #expect(raw.hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE xmeml>\n"))
        let root = try parseXML(data)
        #expect(root.name == "xmeml")
        #expect(attr(root, "version") == "5")

        let sequence = try #require(child(root, "sequence"))
        #expect(attr(sequence, "id") == "sequence-1")
        #expect(text(child(sequence, "name")) == "Main & <Cut>")
        // 11s at 30000/1001 = 330 frames.
        #expect(text(child(sequence, "duration")) == "330")
        let sequenceRate = try rateValues(sequence)
        #expect(sequenceRate.ntsc == "TRUE")
        #expect(sequenceRate.timebase == "30")

        let media = try #require(child(sequence, "media"))
        let video = try #require(child(media, "video"))
        let format = try #require(child(video, "format"))
        let characteristics = try #require(child(format, "samplecharacteristics"))
        #expect(text(child(characteristics, "width")) == "1920")
        #expect(text(child(characteristics, "height")) == "1080")
        #expect(text(child(characteristics, "colordepth")) == "24")
        let formatRate = try rateValues(characteristics)
        #expect(formatRate.ntsc == "TRUE")
        #expect(formatRate.timebase == "30")

        // Video tracks stack bottom-first: primary "Main" track then the "Titles" overlay.
        let videoTracks = children(video, "track")
        #expect(videoTracks.count == 2)
        #expect(text(child(videoTracks[0], "enabled")) == "TRUE")
        #expect(text(child(videoTracks[0], "locked")) == "FALSE")
        #expect(text(child(videoTracks[1], "enabled")) == "TRUE")

        let mainItems = children(videoTracks[0], "clipitem")
        #expect(mainItems.count == 3)
        #expect(mainItems.map { text(child($0, "name")) ?? "" }
            == ["a.mov", "voice & <take>.mov", "voice & <take>.mov"])

        // clipA: source frames [60, 180) of a 300-frame file, placed on [0, 120).
        let clipA = mainItems[0]
        #expect(attr(clipA, "id") == "clipitem-1")
        #expect(text(child(clipA, "enabled")) == "TRUE")
        #expect(text(child(clipA, "duration")) == "300")
        #expect(text(child(clipA, "start")) == "0")
        #expect(text(child(clipA, "end")) == "120")
        #expect(text(child(clipA, "in")) == "60")
        #expect(text(child(clipA, "out")) == "180")
        #expect(child(clipA, "stillframe") == nil)
        #expect(child(clipA, "filter") == nil)
        let rateA = try rateValues(clipA)
        #expect(rateA.ntsc == "TRUE")
        #expect(rateA.timebase == "30")
        let fileA = try #require(child(clipA, "file"))
        #expect(attr(fileA, "id") == "file-1")
        #expect(text(child(fileA, "name")) == "a.mov")
        #expect(text(child(fileA, "pathurl")) == "file://localhost/Users/test/Media/a.mov")
        #expect(text(child(fileA, "duration")) == "300")
        let fileAMedia = try #require(child(fileA, "media"))
        let fileAVideo = try #require(child(fileAMedia, "video"))
        let fileACharacteristics = try #require(child(fileAVideo, "samplecharacteristics"))
        #expect(text(child(fileACharacteristics, "width")) == "1920")
        #expect(text(child(fileACharacteristics, "height")) == "1080")
        let sourceTrackA = try #require(child(clipA, "sourcetrack"))
        #expect(text(child(sourceTrackA, "mediatype")) == "video")
        #expect(text(child(sourceTrackA, "trackindex")) == "1")

        // clipB: 2x speed source [0, 240) on [120, 240), with a Time Remap filter.
        let clipB = mainItems[1]
        #expect(text(child(clipB, "duration")) == "360")
        #expect(text(child(clipB, "start")) == "120")
        #expect(text(child(clipB, "end")) == "240")
        #expect(text(child(clipB, "in")) == "0")
        #expect(text(child(clipB, "out")) == "240")
        let fileB = try #require(child(clipB, "file"))
        #expect(attr(fileB, "id") == "file-2")
        #expect(text(child(fileB, "name")) == "voice & <take>.mov")
        let pathB = try #require(text(child(fileB, "pathurl")))
        #expect(pathB.hasPrefix("file://localhost/Users/test/Media/voice%20"))
        #expect(pathB.hasSuffix("%3Ctake%3E.mov"))
        #expect(text(child(fileB, "duration")) == "360")
        let filter = try #require(child(clipB, "filter"))
        let remap = try #require(child(filter, "effect"))
        #expect(text(child(remap, "name")) == "Time Remap")
        #expect(text(child(remap, "effectid")) == "timeremap")
        #expect(text(child(remap, "mediatype")) == "video")
        let remapParams = children(remap, "parameter")
        let speedParam = try #require(remapParams.first { text(child($0, "parameterid")) == "speed" })
        #expect(text(child(speedParam, "value")) == "200")
        let graphParam = try #require(remapParams.first { text(child($0, "parameterid")) == "graphdict" })
        let keyframes = children(graphParam, "keyframe")
        #expect(keyframes.count == 2)
        #expect(text(child(keyframes[0], "when")) == "0")
        #expect(text(child(keyframes[0], "value")) == "0")
        #expect(text(child(keyframes[1], "when")) == "120")
        #expect(text(child(keyframes[1], "value")) == "240")

        // clipC reuses file-2 instead of duplicating the file definition.
        let clipC = mainItems[2]
        #expect(text(child(clipC, "start")) == "300")
        #expect(text(child(clipC, "end")) == "330")
        #expect(text(child(clipC, "in")) == "0")
        #expect(text(child(clipC, "out")) == "30")
        #expect(text(child(clipC, "duration")) == "360")
        let fileC = try #require(child(clipC, "file"))
        #expect(attr(fileC, "id") == "file-2")
        #expect(child(fileC, "name") == nil)

        // Overlay track: Text generatoritem then the still clipitem.
        let title = try #require(child(videoTracks[1], "generatoritem"))
        #expect(attr(title, "id") == "generatoritem-1")
        #expect(text(child(title, "name")) == "标题 & <Review> \"ok\"")
        #expect(text(child(title, "duration")) == "330")
        #expect(text(child(title, "in")) == "0")
        #expect(text(child(title, "out")) == "60")
        #expect(text(child(title, "start")) == "30")
        #expect(text(child(title, "end")) == "90")
        #expect(text(child(title, "enabled")) == "TRUE")
        #expect(text(child(title, "anamorphic")) == "FALSE")
        #expect(text(child(title, "alphatype")) == "black")
        let titleRate = try rateValues(title)
        #expect(titleRate.ntsc == "TRUE")
        #expect(titleRate.timebase == "30")
        let generator = try #require(child(title, "effect"))
        #expect(text(child(generator, "name")) == "Text")
        #expect(text(child(generator, "effectid")) == "Text")
        #expect(text(child(generator, "effectcategory")) == "Text")
        #expect(text(child(generator, "effecttype")) == "generator")
        #expect(text(child(generator, "mediatype")) == "video")
        let titleParams = children(generator, "parameter")
        func titleParam(_ identifier: String) -> XMLElement? {
            titleParams.first { text(child($0, "parameterid")) == identifier }
        }
        #expect(text(child(try #require(titleParam("str")), "value")) == "标题 & <Review> \"ok\"")
        #expect(text(child(try #require(titleParam("fontname")), "value")) == "PingFang SC")
        #expect(text(child(try #require(titleParam("fontsize")), "value")) == "130")
        #expect(text(child(try #require(titleParam("fontstyle")), "value")) == "1")
        #expect(text(child(try #require(titleParam("fontalign")), "value")) == "1")
        let fontColorParam = try #require(titleParam("fontcolor"))
        let fontColor = try #require(child(fontColorParam, "value"))
        #expect(text(child(fontColor, "alpha")) == "255")
        #expect(text(child(fontColor, "red")) == "255")
        #expect(text(child(fontColor, "green")) == "230")
        #expect(text(child(fontColor, "blue")) == "51")
        let originParam = try #require(titleParam("origin"))
        let origin = try #require(child(originParam, "value"))
        #expect(text(child(origin, "horiz")) == "0")
        #expect(text(child(origin, "vert")) == "0.34375")
        let titleSource = try #require(child(title, "sourcetrack"))
        #expect(text(child(titleSource, "mediatype")) == "video")

        let still = try #require(child(videoTracks[1], "clipitem"))
        #expect(attr(still, "id") == "clipitem-4")
        #expect(text(child(still, "name")) == "still.png")
        #expect(text(child(still, "duration")) == "60")
        #expect(text(child(still, "start")) == "150")
        #expect(text(child(still, "end")) == "210")
        #expect(text(child(still, "in")) == "0")
        #expect(text(child(still, "out")) == "60")
        #expect(text(child(still, "stillframe")) == "TRUE")
        let fileStill = try #require(child(still, "file"))
        #expect(attr(fileStill, "id") == "file-3")
        #expect(text(child(fileStill, "pathurl")) == "file://localhost/Users/test/Media/still.png")
        // FCP 7 stores still durations in minutes.
        #expect(text(child(fileStill, "duration")) == "1")
        let stillMedia = try #require(child(fileStill, "media"))
        let stillVideo = try #require(child(stillMedia, "video"))
        #expect(text(child(stillVideo, "duration")) == "1")
        #expect(text(child(stillVideo, "stillframe")) == "TRUE")

        // Audio: format + stereo output group, then Music and muted Voice tracks.
        let audio = try #require(child(media, "audio"))
        let audioFormat = try #require(child(audio, "format"))
        let audioCharacteristics = try #require(child(audioFormat, "samplecharacteristics"))
        #expect(text(child(audioCharacteristics, "depth")) == "16")
        #expect(text(child(audioCharacteristics, "samplerate")) == "48000")
        let outputs = try #require(child(audio, "outputs"))
        let group = try #require(child(outputs, "group"))
        #expect(text(child(group, "index")) == "1")
        #expect(text(child(group, "numchannels")) == "2")
        #expect(text(child(group, "downmix")) == "0")
        #expect(children(group, "channel").count == 2)

        let audioTracks = children(audio, "track")
        #expect(audioTracks.count == 2)
        #expect(text(child(audioTracks[0], "enabled")) == "TRUE")
        #expect(text(child(audioTracks[0], "locked")) == "FALSE")
        #expect(text(child(audioTracks[1], "enabled")) == "FALSE")

        let music = try #require(child(audioTracks[0], "clipitem"))
        #expect(attr(music, "id") == "clipitem-5")
        #expect(text(child(music, "name")) == "music.wav")
        #expect(text(child(music, "enabled")) == "TRUE")
        #expect(text(child(music, "duration")) == "599")
        #expect(text(child(music, "start")) == "0")
        #expect(text(child(music, "end")) == "120")
        #expect(text(child(music, "in")) == "30")
        #expect(text(child(music, "out")) == "150")
        let fileMusic = try #require(child(music, "file"))
        #expect(attr(fileMusic, "id") == "file-4")
        #expect(text(child(fileMusic, "pathurl")) == "file://localhost/Users/test/Media/music.wav")
        #expect(text(child(fileMusic, "duration")) == "599")
        let fileMusicMedia = try #require(child(fileMusic, "media"))
        let fileMusicAudio = try #require(child(fileMusicMedia, "audio"))
        let musicCharacteristics = try #require(child(fileMusicAudio, "samplecharacteristics"))
        #expect(text(child(musicCharacteristics, "depth")) == "16")
        #expect(text(child(musicCharacteristics, "samplerate")) == "48000")
        #expect(text(child(fileMusicAudio, "channelcount")) == "2")
        let musicSource = try #require(child(music, "sourcetrack"))
        #expect(text(child(musicSource, "mediatype")) == "audio")
        #expect(text(child(musicSource, "trackindex")) == "1")

        let voice = try #require(child(audioTracks[1], "clipitem"))
        #expect(attr(voice, "id") == "clipitem-6")
        #expect(text(child(voice, "name")) == "voice.wav")
        #expect(text(child(voice, "enabled")) == "FALSE")
        #expect(text(child(voice, "duration")) == "240")
        #expect(text(child(voice, "start")) == "30")
        #expect(text(child(voice, "end")) == "90")
        #expect(text(child(voice, "in")) == "0")
        #expect(text(child(voice, "out")) == "60")
        let fileVoice = try #require(child(voice, "file"))
        #expect(attr(fileVoice, "id") == "file-5")
        #expect(text(child(fileVoice, "pathurl")) == "file://localhost/Users/test/Media/voice.wav")
        #expect(text(child(fileVoice, "duration")) == "240")
    }

    @Test("escapes XML metacharacters in names, text parameters, and path URLs")
    func escaping() throws {
        let fixture = try makeXMLFixture()
        let data = try XMEMLExporter.export(
            project: fixture.project,
            sequenceID: fixture.rootID,
            assetPaths: fixture.assetPaths,
            assetDurations: fixture.assetDurations
        )
        let raw = try #require(String(data: data, encoding: .utf8))
        #expect(raw.contains("<name>Main &amp; &lt;Cut&gt;</name>"))
        #expect(raw.contains("<name>voice &amp; &lt;take&gt;.mov</name>"))
        #expect(raw.contains("<name>标题 &amp; &lt;Review&gt; \"ok\"</name>"))
        #expect(raw.contains("<value>标题 &amp; &lt;Review&gt; \"ok\"</value>"))
        #expect(raw.contains("pathurl>file://localhost/Users/test/Media/voice%20&amp;%20%3Ctake%3E.mov</pathurl>"))
        #expect(!raw.contains("<take>"))
        #expect(!raw.contains("<Review>"))
    }

    @Test("supports integer frame rates, rejects non-XMEML rates, and handles audio-only sequences")
    func frameRatesAndAudioOnly() throws {
        let videoAsset = AssetID()
        let clip = try Clip(
            assetID: videoAsset,
            sourceRange: try range(0, 2),
            destRange: try range(0, 2)
        )
        let track = try Track(kind: .video, name: "V1", clips: [clip])
        let sequence = try Sequence(
            id: SequenceID(),
            name: "PAL",
            frameRate: rt(25),
            tracks: [track]
        )
        let project = try Project(frameRate: rt(25), sequences: [sequence])
        let data = try XMEMLExporter.export(
            project: project,
            assetPaths: [videoAsset: "/media/pal.mov"],
            assetDurations: [videoAsset: rt(4)]
        )
        let root = try parseXML(data)
        let sequenceElement = try #require(child(root, "sequence"))
        #expect(text(child(sequenceElement, "duration")) == "50")
        let rate = try rateValues(sequenceElement)
        #expect(rate.ntsc == "FALSE")
        #expect(rate.timebase == "25")
        let media = try #require(child(sequenceElement, "media"))
        let video = try #require(child(media, "video"))
        let tracks = children(video, "track")
        #expect(tracks.count == 1)
        let clipitem = try #require(child(tracks[0], "clipitem"))
        #expect(text(child(clipitem, "duration")) == "100")
        #expect(text(child(clipitem, "start")) == "0")
        #expect(text(child(clipitem, "end")) == "50")
        #expect(text(child(clipitem, "in")) == "0")
        #expect(text(child(clipitem, "out")) == "50")
        #expect(children(try #require(child(media, "audio")), "track").isEmpty)

        // 12.5 fps is neither an integer nor an NTSC timebase; FCPXML still exports it.
        let oddSequence = try Sequence(
            id: SequenceID(),
            name: "Odd",
            frameRate: rt(25, 2),
            tracks: [
                try Track(
                    kind: .video,
                    name: "V1",
                    clips: [
                        try Clip(
                            assetID: videoAsset,
                            sourceRange: try TimeRange(start: rt(0), end: rt(2)),
                            destRange: try TimeRange(start: rt(0), end: rt(2))
                        )
                    ]
                )
            ]
        )
        let oddProject = try Project(frameRate: rt(25, 2), sequences: [oddSequence])
        #expect {
            _ = try XMEMLExporter.export(
                project: oddProject,
                assetPaths: [videoAsset: "/media/odd.mov"]
            )
        } throws: { error in
            guard case let InterchangeXMLExportError.unsupportedFrameRate(message) = error else {
                return false
            }
            return !message.isEmpty
        }
        let fcpxml = try FCPXMLExporter.export(
            project: oddProject,
            assetPaths: [videoAsset: "/media/odd.mov"]
        )
        let fcpxmlRoot = try parseXML(fcpxml)
        let fcpxmlResources = try #require(child(fcpxmlRoot, "resources"))
        let format = try #require(child(fcpxmlResources, "format"))
        #expect(attr(format, "frameDuration") == "2/25s")

        // Audio-only sequence: no video tracks, one audio track with the clip.
        let audioAsset = AssetID()
        let audioClip = try Clip(
            assetID: audioAsset,
            sourceRange: try range(0, 2),
            destRange: try range(0, 2)
        )
        let audioSequence = try Sequence(
            id: SequenceID(),
            name: "Audio Only",
            frameRate: rt(25),
            tracks: [try Track(kind: .audio, name: "A1", clips: [audioClip])]
        )
        let audioProject = try Project(frameRate: rt(25), sequences: [audioSequence])
        let audioData = try XMEMLExporter.export(
            project: audioProject,
            assetPaths: [audioAsset: "/media/line.wav"],
            assetDurations: [audioAsset: rt(5)]
        )
        let audioRoot = try parseXML(audioData)
        let audioSequenceElement = try #require(child(audioRoot, "sequence"))
        let audioMedia = try #require(child(audioSequenceElement, "media"))
        #expect(children(try #require(child(audioMedia, "video")), "track").isEmpty)
        let audioTracks = children(try #require(child(audioMedia, "audio")), "track")
        #expect(audioTracks.count == 1)
        let audioItem = try #require(child(audioTracks[0], "clipitem"))
        #expect(text(child(audioItem, "name")) == "line.wav")
        #expect(text(child(audioItem, "duration")) == "125")
        #expect(text(child(audioItem, "start")) == "0")
        #expect(text(child(audioItem, "end")) == "50")
    }

    @Test("rejects unknown sequences, missing asset paths, and nested sequence clips")
    func errors() throws {
        let fixture = try makeXMLFixture()
        let childData = try XMEMLExporter.export(
            project: fixture.project,
            sequenceID: fixture.childID,
            assetPaths: fixture.assetPaths,
            assetDurations: fixture.assetDurations
        )
        let childRoot = try parseXML(childData)
        #expect(text(child(try #require(child(childRoot, "sequence")), "name")) == "Child")

        #expect(throws: InterchangeXMLExportError.sequenceNotFound) {
            _ = try XMEMLExporter.export(
                project: fixture.project,
                sequenceID: SequenceID()
            )
        }
        #expect(throws: InterchangeXMLExportError.missingAssetPath(fixture.assetA)) {
            _ = try XMEMLExporter.export(
                project: fixture.project,
                sequenceID: fixture.rootID,
                assetPaths: {
                    var paths = fixture.assetPaths
                    paths.removeValue(forKey: fixture.assetA)
                    return paths
                }(),
                assetDurations: fixture.assetDurations
            )
        }

        let innerClip = try Clip(
            assetID: AssetID(),
            sourceRange: try range(0, 2),
            destRange: try range(0, 2)
        )
        let referencedChild = try Sequence(
            id: fixture.childID,
            name: "Child",
            frameRate: rt(25),
            tracks: [try Track(kind: .video, name: "V1", clips: [innerClip])]
        )
        let nestedClip = try Clip(
            assetID: AssetID(),
            sourceKind: .sequence,
            nestedSequenceID: referencedChild.id,
            sourceRange: try range(0, 1),
            destRange: try range(0, 1)
        )
        let nestedSequence = try Sequence(
            id: SequenceID(),
            name: "Nested",
            frameRate: rt(25),
            tracks: [try Track(kind: .video, name: "V1", clips: [nestedClip])]
        )
        let nestedProject = try Project(frameRate: rt(25), sequences: [nestedSequence, referencedChild])
        #expect {
            _ = try XMEMLExporter.export(project: nestedProject)
        } throws: { error in
            guard case let InterchangeXMLExportError.unrepresentableClip(clipID, reason) = error else {
                return false
            }
            return clipID == nestedClip.id && !reason.isEmpty
        }
    }
}

// swiftlint:enable file_length type_body_length function_body_length
