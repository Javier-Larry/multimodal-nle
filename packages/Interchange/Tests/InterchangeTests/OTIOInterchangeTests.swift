// swiftlint:disable function_body_length large_tuple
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

private func makeRichProject() throws -> (
    project: Project,
    rootID: SequenceID,
    assetPaths: [AssetID: String]
) {
    let assetA = AssetID()
    let assetB = AssetID()
    let assetMusic = AssetID()
    let childID = SequenceID()
    let assetChild = AssetID()

    let childClip = try Clip(
        assetID: assetChild,
        sourceRange: try range(0, 4),
        destRange: try range(0, 4)
    )
    let child = try Sequence(
        id: childID,
        name: "Child",
        tracks: [try Track(kind: .video, clips: [childClip])],
        markers: [
            try Marker(time: rt(1), name: "child mark", color: .green)
        ]
    )

    let secondary = try ClipSecondaryGrade(
        hueCenter: 0.1,
        hueWidth: 0.15,
        softness: 0.04,
        saturationLow: 0.2,
        saturationHigh: 0.9,
        luminanceLow: 0.05,
        luminanceHigh: 0.95,
        invert: false,
        grade: try ClipColorGrade(exposure: 0.5, saturation: 0.8)
    )
    let animation = try ClipAnimation(tracks: [
        try TransformTrack(
            property: .positionX,
            keyframes: [
                try TransformKeyframe(time: .zero, value: 0),
                try TransformKeyframe(time: rt(2), value: 0.2)
            ]
        )
    ])
    let audio = try ClipAudioSettings(
        gain: 0.8,
        fadeIn: rt(1, 2),
        fadeOut: rt(1, 2),
        volumeKeyframes: [
            try AudioKeyframe(time: .zero, gain: 1),
            try AudioKeyframe(time: rt(2), gain: 0.4)
        ]
    )
    let transition = try Transition(kind: .crossDissolve, duration: rt(1, 2))
    // 2x speed: 8s of media occupies 4s on the timeline.
    let clipA = try Clip(
        assetID: assetA,
        sourceRange: try range(2, 10),
        destRange: try range(0, 4),
        speed: try ClipSpeed(num: 2, den: 1),
        transform: try ClipTransform(positionX: 0.1, scale: 1.2),
        blendMode: .screen,
        transitionOut: transition,
        animation: animation,
        audio: audio,
        color: try ClipColorGrade(exposure: 0.3, contrast: 0.1),
        chromaKey: try ClipChromaKey(
            keyColor: try ClipColorRGB(red: 0, green: 1, blue: 0),
            tolerance: 0.2
        ),
        secondaryGrade: secondary
    )
    let clipB = try Clip(
        assetID: assetB,
        sourceRange: try range(0, 4),
        destRange: try range(4, 8)
    )
    let clipAfterGap = try Clip(
        assetID: assetB,
        sourceRange: try range(0, 1),
        destRange: try range(9, 10)
    )
    let topTrack = try Track(
        kind: .video,
        name: "V1",
        clips: [clipA, clipB, clipAfterGap]
    )
    let text = try ClipText(
        content: "标题",
        fontSize: 0.12,
        color: try ClipColorRGB(red: 1, green: 0.9, blue: 0.2)
    )
    let textClip = try Clip(
        assetID: AssetID(),
        sourceKind: .text,
        text: text,
        sourceRange: try range(0, 2),
        destRange: try range(1, 3)
    )
    let textTrack = try Track(kind: .video, name: "Text", clips: [textClip])
    let nestedClip = try Clip(
        assetID: AssetID(),
        sourceKind: .sequence,
        nestedSequenceID: childID,
        sourceRange: try range(0, 2),
        destRange: try range(0, 2)
    )
    let nestedTrack = try Track(kind: .video, name: "Nested", clips: [nestedClip])
    let musicClip = try Clip(
        assetID: assetMusic,
        sourceRange: try range(0, 6),
        destRange: try range(0, 6),
        audio: audio
    )
    let audioTrack = try Track(
        kind: .audio,
        name: "Music",
        isMuted: true,
        isLocked: true,
        clips: [musicClip]
    )
    let markers = [
        try Marker(time: rt(1), name: "intro", color: .blue),
        try Marker(time: rt(5), name: "peak", color: .orange)
    ]
    let root = try Sequence(
        id: SequenceID(),
        name: "Main",
        frameRate: try RationalTime(num: 24, den: 1),
        tracks: [topTrack, textTrack, nestedTrack, audioTrack],
        markers: markers
    )
    let project = try Project(
        frameRate: try RationalTime(num: 24, den: 1),
        sequences: [root, child]
    )
    return (
        project,
        root.id,
        [
            assetA: "/media/a.mov",
            assetB: "/media/b.png",
            assetMusic: "/media/music.wav",
            assetChild: "/media/child.mov"
        ]
    )
}

@Suite("OTIO interchange")
struct OTIOInterchangeTests {
    @Test("export writes OTIO structure and metadata, import round-trips exactly")
    func roundTrip() throws {
        let fixture = try makeRichProject()
        let data = try OTIOExporter.export(
            project: fixture.project,
            sequenceID: fixture.rootID,
            assetPaths: fixture.assetPaths
        )
        let json = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(json["OTIO_SCHEMA"] as? String == "Timeline.1")
        #expect(json["name"] as? String == "Main")
        let stack = try #require(json["tracks"] as? [String: Any])
        #expect(stack["OTIO_SCHEMA"] as? String == "Stack.1")
        let tracks = try #require(stack["children"] as? [[String: Any]])
        #expect(tracks.count == 4)
        let trackIndexes = tracks.compactMap {
            (($0["metadata"] as? [String: Any])?["mnle"] as? [String: Any])?["trackIndex"] as? Int
        }
        #expect(trackIndexes == [3, 2, 1, 0])

        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("Clip.2"))
        #expect(text.contains("LinearTimeWarp.1"))
        #expect(text.contains("\"time_scalar\" : 2"))
        #expect(text.contains("ExternalReference.1"))
        #expect(text.contains("GeneratorReference.1"))
        #expect(text.contains("Gap.1"))
        #expect(text.contains("\"OTIO_SCHEMA\" : \"Stack.1\""))
        #expect(text.contains("Marker.2"))
        #expect(text.contains("file:///media/a.mov"))
        #expect(text.contains("secondaryGrade"))
        #expect(text.contains("volumeKeyframes"))

        let imported = try OTIOImporter.decode(data)
        #expect(imported.sequenceID == fixture.rootID)
        #expect(imported.project == fixture.project)
        #expect(imported.assetPaths == fixture.assetPaths)
        #expect(imported.warnings.isEmpty)
    }

    @Test("export selects a sequence by id and rejects missing sequences")
    func sequenceSelection() throws {
        let fixture = try makeRichProject()
        let childID = try #require(fixture.project.sequences.last?.id)
        let data = try OTIOExporter.export(
            project: fixture.project,
            sequenceID: childID,
            assetPaths: fixture.assetPaths
        )
        let json = try #require(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(json["name"] as? String == "Child")
        #expect(throws: OTIOError.sequenceNotFound) {
            _ = try OTIOExporter.export(
                project: fixture.project,
                sequenceID: SequenceID()
            )
        }
    }

    @Test("imports a foreign OTIO timeline with gaps, speed, markers, and legacy references")
    func foreignImport() throws {
        let json = """
        {
          "OTIO_SCHEMA": "Timeline.1",
          "name": "Foreign",
          "global_start_time": {
            "OTIO_SCHEMA": "RationalTime.1", "value": 0, "rate": 24
          },
          "tracks": {
            "OTIO_SCHEMA": "Stack.1",
            "children": [
              {
                "OTIO_SCHEMA": "Track.1",
                "name": "V1",
                "kind": "Video",
                "children": [
                  {
                    "OTIO_SCHEMA": "Gap.1",
                    "name": "lead",
                    "source_range": {
                      "OTIO_SCHEMA": "TimeRange.1",
                      "start_time": {"OTIO_SCHEMA": "RationalTime.1", "value": 0, "rate": 24},
                      "duration": {"OTIO_SCHEMA": "RationalTime.1", "value": 1, "rate": 24}
                    }
                  },
                  {
                    "OTIO_SCHEMA": "Clip.1",
                    "name": "A",
                    "source_range": {
                      "OTIO_SCHEMA": "TimeRange.1",
                      "start_time": {"OTIO_SCHEMA": "RationalTime.1", "value": 2, "rate": 24},
                      "duration": {"OTIO_SCHEMA": "RationalTime.1", "value": 4, "rate": 24}
                    },
                    "effects": [
                      {"OTIO_SCHEMA": "LinearTimeWarp.1", "time_scalar": 0.5}
                    ],
                    "media_reference": {
                      "OTIO_SCHEMA": "ExternalReference.1",
                      "target_url": "file:///media/a.mov",
                      "available_range": null
                    }
                  },
                  {
                    "OTIO_SCHEMA": "Clip.2",
                    "name": "B",
                    "source_range": {
                      "OTIO_SCHEMA": "TimeRange.1",
                      "start_time": {"OTIO_SCHEMA": "RationalTime.1", "value": 0, "rate": 24},
                      "duration": {"OTIO_SCHEMA": "RationalTime.1", "value": 2, "rate": 24}
                    },
                    "effects": [],
                    "media_references": {
                      "DEFAULT_MEDIA": {
                        "OTIO_SCHEMA": "ExternalReference.1",
                        "target_url": "/media/b.png"
                      }
                    },
                    "active_media_reference_key": "DEFAULT_MEDIA"
                  }
                ]
              }
            ],
            "markers": [
              {
                "OTIO_SCHEMA": "Marker.2",
                "name": "beat",
                "color": "RED",
                "marked_range": {
                  "OTIO_SCHEMA": "TimeRange.1",
                  "start_time": {"OTIO_SCHEMA": "RationalTime.1", "value": 3, "rate": 24},
                  "duration": {"OTIO_SCHEMA": "RationalTime.1", "value": 0, "rate": 24}
                }
              }
            ]
          }
        }
        """
        let result = try OTIOImporter.decode(Data(json.utf8))
        let sequence = try #require(
            result.project.sequences.first(where: { $0.id == result.sequenceID })
        )
        #expect(sequence.name == "Foreign")
        #expect(sequence.markers.count == 1)
        #expect(sequence.markers.first?.name == "beat")
        #expect(sequence.markers.first?.color == .red)
        #expect(result.project.frameRate == rt(24))
        let track = try #require(sequence.tracks.first)
        #expect(track.kind == .video)
        #expect(track.clips.count == 2)

        let first = track.clips[0]
        // OTIO time is value/rate seconds: 2 frames at 24 fps = 1/12s.
        #expect(first.sourceRange.start == rt(2, 24))
        #expect(first.speed == (try ClipSpeed(num: 1, den: 2)))
        // Half-speed plays 4 frames of media over 8 frames, after a 1 frame gap.
        #expect(first.destRange.start == rt(1, 24))
        #expect(first.destRange.end == rt(9, 24))
        #expect(result.assetPaths[first.assetID] == "/media/a.mov")
        let second = track.clips[1]
        #expect(second.sourceKind == .image)
        #expect(second.destRange.start == rt(9, 24))
        #expect(second.destRange.end == rt(11, 24))
        #expect(result.assetPaths[second.assetID] == "/media/b.png")
        #expect(sequence.markers.first?.time == rt(3, 24))
    }

    @Test("rejects malformed input")
    func rejectsMalformed() throws {
        #expect(throws: OTIOError.invalidJSON) {
            _ = try OTIOImporter.decode(Data("not json".utf8))
        }
        #expect(throws: OTIOError.unsupportedSchema("Clip.1")) {
            _ = try OTIOImporter.decode(
                Data("{\"OTIO_SCHEMA\":\"Clip.1\"}".utf8)
            )
        }
    }
}

// swiftlint:enable function_body_length large_tuple
