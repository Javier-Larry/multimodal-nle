import Foundation
import Testing
import TimelineCore

@Suite("Identifiers")
struct IdentifiersTests {
    @Test("generates distinct IDs")
    func generatesDistinctIDs() {
        #expect(AssetID() != AssetID())
        #expect(SequenceID() != SequenceID())
        #expect(TrackID() != TrackID())
        #expect(ClipID() != ClipID())
    }

    @Test("encodes a lowercase UUID string")
    func encodesLowercaseUUID() throws {
        let uuid = try #require(UUID(uuidString: "6F1C2D3E-4A5B-4C6D-8E7F-901234567890"))
        let id = ClipID(rawValue: uuid)
        let data = try JSONEncoder().encode(id)
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(json == "\"6f1c2d3e-4a5b-4c6d-8e7f-901234567890\"")
        #expect(id.description == "6f1c2d3e-4a5b-4c6d-8e7f-901234567890")
    }

    @Test("decodes UUIDs case-insensitively")
    func decodesCaseInsensitively() throws {
        let uuid = try #require(UUID(uuidString: "6f1c2d3e-4a5b-4c6d-8e7f-901234567890"))
        let data = Data("\"6F1C2D3E-4A5B-4C6D-8E7F-901234567890\"".utf8)
        let decoded = try JSONDecoder().decode(AssetID.self, from: data)

        #expect(decoded.rawValue == uuid)
    }

    @Test("describes every ID type as lowercase")
    func describesEveryIDType() throws {
        let uuid = try #require(UUID(uuidString: "6F1C2D3E-4A5B-4C6D-8E7F-901234567890"))
        let expected = "6f1c2d3e-4a5b-4c6d-8e7f-901234567890"

        #expect(AssetID(rawValue: uuid).description == expected)
        #expect(SequenceID(rawValue: uuid).description == expected)
        #expect(TrackID(rawValue: uuid).description == expected)
        #expect(ClipID(rawValue: uuid).description == expected)
    }

    @Test("rejects a non-UUID string")
    func rejectsNonUUIDString() {
        let data = Data("\"not-a-uuid\"".utf8)

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(TrackID.self, from: data)
        }
    }

    @Test("round-trips every ID type")
    func roundTripsEveryIDType() throws {
        let uuid = try #require(UUID(uuidString: "0A1B2C3D-4E5F-4A6B-8C7D-9E0F1A2B3C4D"))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let asset = AssetID(rawValue: uuid)
        let sequence = SequenceID(rawValue: uuid)
        let track = TrackID(rawValue: uuid)
        let clip = ClipID(rawValue: uuid)

        #expect(try decoder.decode(AssetID.self, from: encoder.encode(asset)) == asset)
        #expect(try decoder.decode(SequenceID.self, from: encoder.encode(sequence)) == sequence)
        #expect(try decoder.decode(TrackID.self, from: encoder.encode(track)) == track)
        #expect(try decoder.decode(ClipID.self, from: encoder.encode(clip)) == clip)
    }
}
