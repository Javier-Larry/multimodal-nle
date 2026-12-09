import Foundation
import Testing
import TimelineCore

private let markerSequenceUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
private let markerTrackUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
private let markerClipUUID = "11111111-1111-4111-8111-111111111111"
private let markerAssetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
private let markerUUID = "99999999-9999-4999-8999-999999999999"

@Suite("Markers")
struct MarkerTests {
    @Test("adds a marker to a sequence")
    func addsMarker() throws {
        let project = try makeEditProject()
        let marker = Marker(time: try editTime(3), name: "Beat")

        let result = try project.addingMarker(marker, to: editSequenceID())

        #expect(result.sequences.first?.markers == [marker])
        #expect(result.sequences.first?.markers.first?.color == .orange)
    }

    @Test("removes a marker by ID")
    func removesMarker() throws {
        let first = Marker(time: try editTime(3), name: "Beat")
        let second = Marker(time: try editTime(8), name: "Cut")
        let project = try makeEditProject()
            .addingMarker(first, to: editSequenceID())
            .addingMarker(second, to: editSequenceID())

        let result = try project.removingMarker(first.id, from: editSequenceID())

        #expect(result.sequences.first?.markers == [second])
    }

    @Test("rejects removing an unknown marker")
    func rejectsUnknownMarker() throws {
        let project = try makeEditProject()
        let missing = MarkerID()

        #expect(throws: TimelineEditError.markerNotFound(missing)) {
            _ = try project.removingMarker(missing, from: editSequenceID())
        }
    }

    @Test("rejects an unknown sequence")
    func rejectsUnknownSequence() throws {
        let project = try makeEditProject()
        let missing = SequenceID()

        #expect(throws: TimelineEditError.sequenceNotFound(missing)) {
            _ = try project.addingMarker(Marker(time: .zero), to: missing)
        }
        #expect(throws: TimelineEditError.sequenceNotFound(missing)) {
            _ = try project.removingMarker(MarkerID(), from: missing)
        }
    }

    @Test("rejects duplicate marker IDs inside a sequence")
    func rejectsDuplicateMarkerIDs() throws {
        let marker = Marker(time: try editTime(1), name: "One")

        #expect(throws: TimelineModelError.duplicateMarkerID(marker.id)) {
            _ = try Sequence(name: "Bad", markers: [marker, marker])
        }
    }

    @Test("markers survive trim and ripple edits")
    func survivesTrimAndRipple() throws {
        let marker = Marker(time: try editTime(3), name: "Beat")
        let project = try makeEditProject().addingMarker(marker, to: editSequenceID())
        let clip = try #require(try editVideoClips(in: project).first)

        let trimmed = try project.trimmingClip(
            clip.id,
            sourceRange: editRange(100, 104),
            destRange: editRange(0, 4)
        )
        #expect(trimmed.sequences.first?.markers == [marker])

        let rippled = try project.rippleDeletingRange(
            editRange(4, 6),
            in: editSequenceID(),
            track: editVideoTrackID()
        )
        #expect(rippled.sequences.first?.markers == [marker])
    }

    @Test("round-trips markers through JSON")
    func roundTripsJSON() throws {
        let markerID = MarkerID(rawValue: try #require(UUID(uuidString: markerUUID)))
        let marker = Marker(
            id: markerID,
            time: try RationalTime(num: 7, den: 2),
            name: "Beat",
            color: .purple
        )
        let project = try makeEditProject().addingMarker(marker, to: editSequenceID())

        let data = try JSONEncoder().encode(project)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sequences = try #require(root["sequences"] as? [[String: Any]])
        let markers = try #require(sequences.first?["markers"] as? [[String: Any]])
        #expect(markers.count == 1)
        #expect(markers.first?["id"] as? String == markerUUID.lowercased())
        #expect(markers.first?["name"] as? String == "Beat")
        #expect(markers.first?["color"] as? String == "purple")

        let decoded = try JSONDecoder().decode(Project.self, from: data)
        #expect(decoded == project)
    }

    @Test("omits markers when a sequence has none")
    func omitsEmptyMarkers() throws {
        let project = try makeEditProject()
        let data = try JSONEncoder().encode(project)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sequences = try #require(root["sequences"] as? [[String: Any]])

        #expect(sequences.first?["markers"] == nil)
    }

    @Test("decodes older JSON without markers")
    func decodesLegacyJSON() throws {
        let json = """
        {
          "schemaVersion": 1,
          "frameRate": { "num": 24, "den": 1 },
          "sequences": [
            {
              "id": "\(markerSequenceUUID)",
              "name": "Sequence 1",
              "tracks": [
                {
                  "id": "\(markerTrackUUID)",
                  "kind": "video",
                  "clips": [
                    {
                      "id": "\(markerClipUUID)",
                      "assetID": "\(markerAssetUUID)",
                      "sourceRange": {
                        "start": { "num": 0, "den": 1 },
                        "end": { "num": 5, "den": 1 }
                      },
                      "destRange": {
                        "start": { "num": 0, "den": 1 },
                        "end": { "num": 5, "den": 1 }
                      }
                    }
                  ]
                }
              ]
            }
          ]
        }
        """

        let project = try JSONDecoder().decode(Project.self, from: Data(json.utf8))

        #expect(project.sequences.first?.markers == [])
    }
}
