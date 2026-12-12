import Foundation
import Testing
import TimelineCore

private let assetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
private let sequenceUUID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
private let trackUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
private let firstClipUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
private let secondClipUUID = "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"

private func makeRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func makeFixedProject(sequenceFrameRate: RationalTime? = nil) throws -> Project {
    let assetID = AssetID(rawValue: try #require(UUID(uuidString: assetUUID)))
    let sequenceID = SequenceID(rawValue: try #require(UUID(uuidString: sequenceUUID)))
    let trackID = TrackID(rawValue: try #require(UUID(uuidString: trackUUID)))

    let firstClip = try Clip(
        id: ClipID(rawValue: try #require(UUID(uuidString: firstClipUUID))),
        assetID: assetID,
        sourceRange: makeRange(0, 5),
        destRange: makeRange(0, 5)
    )
    let secondClip = try Clip(
        id: ClipID(rawValue: try #require(UUID(uuidString: secondClipUUID))),
        assetID: assetID,
        sourceRange: makeRange(5, 10),
        destRange: makeRange(6, 11)
    )

    let track = try Track(id: trackID, kind: .video, clips: [firstClip, secondClip])
    let sequence = try Sequence(
        id: sequenceID,
        name: "Sequence 1",
        frameRate: sequenceFrameRate,
        tracks: [track]
    )

    return try Project(frameRate: RationalTime(num: 24, den: 1), sequences: [sequence])
}

private func projectJSONString(
    schemaVersion: Int = 1,
    clips: String
) -> String {
    """
    {
      "schemaVersion": \(schemaVersion),
      "frameRate": { "num": 24, "den": 1 },
      "sequences": [
        {
          "id": "\(sequenceUUID)",
          "name": "Sequence 1",
          "tracks": [
            {
              "id": "\(trackUUID)",
              "kind": "video",
              "clips": [\(clips)]
            }
          ]
        }
      ]
    }
    """
}

private let validClipJSON = """
{
  "id": "\(firstClipUUID)",
  "assetID": "\(assetUUID)",
  "sourceRange": { "start": { "num": 0, "den": 1 }, "end": { "num": 5, "den": 1 } },
  "destRange": { "start": { "num": 0, "den": 1 }, "end": { "num": 5, "den": 1 } }
}
"""

@Suite("Project serialization")
struct ProjectSerializationTests {
    @Test("round-trips a full project")
    func roundTripsFullProject() throws {
        let project = try makeFixedProject()
        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)

        #expect(decoded == project)
    }

    @Test("encodes the documented shape and omits an inherited frame rate")
    func encodesDocumentedShape() throws {
        let project = try makeFixedProject()
        let data = try JSONEncoder().encode(project)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(root.keys) == ["schemaVersion", "frameRate", "sequences"])
        #expect(root["bins"] == nil)

        let sequences = try #require(root["sequences"] as? [[String: Any]])
        let sequence = try #require(sequences.first)
        #expect(Set(sequence.keys) == ["id", "name", "tracks"])
        #expect(sequence["frameRate"] == nil)
        #expect(sequence["id"] as? String == sequenceUUID)

        let tracks = try #require(sequence["tracks"] as? [[String: Any]])
        let track = try #require(tracks.first)
        #expect(track["kind"] as? String == "video")
        #expect(track["id"] as? String == trackUUID)

        let clips = try #require(track["clips"] as? [[String: Any]])
        let firstClip = try #require(clips.first)
        #expect(firstClip["id"] as? String == firstClipUUID)
        #expect(firstClip["assetID"] as? String == assetUUID)
    }

    @Test("encodes a sequence frame-rate override")
    func encodesSequenceOverride() throws {
        let project = try makeFixedProject(sequenceFrameRate: RationalTime(num: 30, den: 1))
        let data = try JSONEncoder().encode(project)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sequences = try #require(root["sequences"] as? [[String: Any]])
        let sequence = try #require(sequences.first)

        #expect(sequence["frameRate"] != nil)
    }

    @Test("decodes an explicit sequence frame-rate override")
    func decodesSequenceOverride() throws {
        let json = projectJSONString(clips: validClipJSON)
            .replacingOccurrences(
                of: "\"name\": \"Sequence 1\",",
                with: "\"name\": \"Sequence 1\", \"frameRate\": { \"num\": 30, \"den\": 1 },"
            )
        let decoded = try JSONDecoder().decode(Project.self, from: Data(json.utf8))

        #expect(decoded.sequences.first?.frameRate == (try RationalTime(num: 30, den: 1)))
    }

    @Test("rejects mismatched clip durations while decoding")
    func rejectsDurationMismatch() {
        let invalidClip = """
        {
          "id": "\(firstClipUUID)",
          "assetID": "\(assetUUID)",
          "sourceRange": { "start": { "num": 0, "den": 1 }, "end": { "num": 5, "den": 1 } },
          "destRange": { "start": { "num": 0, "den": 1 }, "end": { "num": 4, "den": 1 } }
        }
        """

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                Project.self,
                from: Data(projectJSONString(clips: invalidClip).utf8)
            )
        }
    }

    @Test("rejects overlapping clips while decoding")
    func rejectsOverlappingClips() {
        let overlappingClip = """
        {
          "id": "\(secondClipUUID)",
          "assetID": "\(assetUUID)",
          "sourceRange": { "start": { "num": 5, "den": 1 }, "end": { "num": 10, "den": 1 } },
          "destRange": { "start": { "num": 4, "den": 1 }, "end": { "num": 9, "den": 1 } }
        }
        """

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                Project.self,
                from: Data(projectJSONString(clips: validClipJSON + "," + overlappingClip).utf8)
            )
        }
    }

    @Test("rejects a non-positive sequence frame rate while decoding")
    func rejectsNonPositiveSequenceFrameRate() {
        let json = projectJSONString(clips: validClipJSON)
            .replacingOccurrences(
                of: "\"name\": \"Sequence 1\",",
                with: "\"name\": \"Sequence 1\", \"frameRate\": { \"num\": 0, \"den\": 1 },"
            )

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        }
    }

    @Test("decodes v2 projects and upgrades them to v3")
    func migratesV2() throws {
        let project = try JSONDecoder().decode(
            Project.self,
            from: Data(projectJSONString(schemaVersion: 2, clips: validClipJSON).utf8)
        )

        #expect(project.schemaVersion == 3)
        let encoded = try JSONEncoder().encode(project)
        let root = try #require(
            try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        #expect(root["schemaVersion"] as? Int == 3)
    }

    @Test("rejects an unsupported schema version while decoding")
    func rejectsUnsupportedSchemaVersion() {
        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(
                Project.self,
                from: Data(projectJSONString(schemaVersion: 4, clips: validClipJSON).utf8)
            )
        }
    }

    @Test("rejects an invalid UUID while decoding")
    func rejectsInvalidUUID() {
        let json = projectJSONString(clips: validClipJSON)
            .replacingOccurrences(of: sequenceUUID, with: "not-a-uuid")

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        }
    }

    @Test("rejects an unknown track kind")
    func rejectsUnknownTrackKind() {
        let json = projectJSONString(clips: validClipJSON)
            .replacingOccurrences(of: "\"kind\": \"video\"", with: "\"kind\": \"data\"")

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(Project.self, from: Data(json.utf8))
        }
    }
}
