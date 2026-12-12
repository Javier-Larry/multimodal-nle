import Foundation
import Testing
import TimelineCore

@Suite("Multi-track model")
struct MultiTrackTests {
    @Test("adds a video track on top of the display order")
    func addsVideoTrackOnTop() throws {
        let project = try makeEditProject()

        let result = try project.addingTrack(kind: .video, in: editSequenceID())

        let tracks = try #require(result.sequences.first?.tracks)
        #expect(tracks.count == 3)
        #expect(tracks.map(\.kind) == [.video, .video, .audio])
        #expect(tracks[0].clips.isEmpty)
    }

    @Test("appends an empty audio track below existing tracks")
    func appendsAudioTrack() throws {
        let project = try makeEditProject()

        let result = try project.addingTrack(kind: .audio, in: editSequenceID())

        let tracks = try #require(result.sequences.first?.tracks)
        #expect(tracks.map(\.kind) == [.video, .audio, .audio])
        #expect(tracks[2].clips.isEmpty)
    }

    @Test("removes an empty track")
    func removesEmptyTrack() throws {
        let project = try makeEditProject()
            .addingTrack(kind: .video, in: editSequenceID())
        let emptyID = try #require(project.sequences.first?.tracks.first?.id)

        let result = try project.removingTrack(emptyID, in: editSequenceID())

        #expect(result.sequences.first?.tracks.count == 2)
    }

    @Test("rejects removing a track that still has clips")
    func rejectsRemovingUsedTrack() throws {
        let project = try makeEditProject()
        let videoID = try editVideoTrackID()

        #expect(throws: TimelineEditError.trackNotEmpty(videoID)) {
            _ = try project.removingTrack(videoID, in: editSequenceID())
        }
    }

    @Test("updates a track name and flags")
    func updatesTrackFlags() throws {
        let project = try makeEditProject()
        let videoID = try editVideoTrackID()

        let result = try project.updatingTrack(
            videoID,
            in: editSequenceID(),
            name: "B-roll",
            isMuted: true,
            isHidden: true,
            isLocked: true
        )

        let track = try #require(result.sequences.first?.tracks.first)
        #expect(track.name == "B-roll")
        #expect(track.isMuted)
        #expect(track.isHidden)
        #expect(track.isLocked)
    }

    @Test("locked tracks reject every clip edit")
    func lockedTrackRejectsEdits() throws {
        let videoID = try editVideoTrackID()
        let project = try makeEditProject()
            .updatingTrack(videoID, in: editSequenceID(), isLocked: true)
        let clipID = try editFirstClipID()

        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.insertingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                at: editTime(5),
                in: editSequenceID(),
                track: videoID
            )
        }
        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.overwritingClip(
                assetID: editSecondAssetID(),
                sourceRange: editRange(0, 2),
                destRange: editRange(5, 7),
                in: editSequenceID(),
                track: videoID
            )
        }
        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.rippleDeletingRange(
                editRange(5, 7),
                in: editSequenceID(),
                track: videoID
            )
        }
        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.trimmingClip(
                clipID,
                sourceRange: editRange(100, 104),
                destRange: editRange(0, 4)
            )
        }
        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.splittingClip(clipID, at: editTime(4))
        }
        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.slidingClip(clipID, to: editTime(1))
        }
        #expect(throws: TimelineEditError.trackLocked(videoID)) {
            _ = try project.slippingClip(clipID, by: editTime(1))
        }
    }

    @Test("locking one track does not block another")
    func lockIsPerTrack() throws {
        let project = try makeEditProject()
            .updatingTrack(editAudioTrackID(), in: editSequenceID(), isLocked: true)
        let originalClipCount = try editVideoClips(in: project).count

        let result = try project.insertingClip(
            assetID: editSecondAssetID(),
            sourceRange: editRange(0, 2),
            at: editTime(5),
            in: editSequenceID(),
            track: editVideoTrackID()
        )

        #expect(try editVideoClips(in: result).count == originalClipCount + 2)
    }

    @Test("rejects unknown tracks when adding or removing")
    func rejectsUnknownSequence() throws {
        let project = try makeEditProject()
        let missingSequence = SequenceID()

        #expect(throws: TimelineEditError.sequenceNotFound(missingSequence)) {
            _ = try project.addingTrack(kind: .video, in: missingSequence)
        }

        let missingTrack = TrackID()
        #expect(throws: TimelineEditError.trackNotFound(missingTrack)) {
            _ = try project.updatingTrack(missingTrack, in: editSequenceID(), name: "x")
        }
        #expect(throws: TimelineEditError.trackNotFound(missingTrack)) {
            _ = try project.removingTrack(missingTrack, in: editSequenceID())
        }
    }
}

@Suite("JSON v2 migration")
struct SchemaMigrationTests {
    private let sequenceUUID = "cccccccc-cccc-4ccc-8ccc-cccccccccccc"
    private let trackUUID = "dddddddd-dddd-4ddd-8ddd-dddddddddddd"
    private let clipUUID = "11111111-1111-4111-8111-111111111111"
    private let assetUUID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

    @Test("decodes v1 projects and upgrades them to v3")
    func migratesV1() throws {
        let project = try JSONDecoder().decode(
            Project.self,
            from: Data(v1JSON.utf8)
        )

        #expect(project.schemaVersion == Project.currentSchemaVersion)
        #expect(project.schemaVersion == 3)
        let track = try #require(project.sequences.first?.tracks.first)
        #expect(track.name == "")
        #expect(!track.isMuted)
        #expect(!track.isHidden)
        #expect(!track.isLocked)

        let migrated = try JSONEncoder().encode(project)
        let root = try #require(
            try JSONSerialization.jsonObject(with: migrated) as? [String: Any]
        )
        #expect(root["schemaVersion"] as? Int == 3)
    }

    @Test("migrateToCurrent re-encodes v1 data as v3")
    func migratesThroughFacade() throws {
        let data = try ProjectJSON.migrateToCurrent(Data(v1JSON.utf8))
        let root = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )

        #expect(root["schemaVersion"] as? Int == 3)
    }

    @Test("v3 omits default track fields and round-trips non-defaults")
    func encodesTrackFields() throws {
        let project = try makeEditProject()
        let data = try JSONEncoder().encode(project)
        let root = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let sequence = try #require((root["sequences"] as? [[String: Any]])?.first)
        let track = try #require((sequence["tracks"] as? [[String: Any]])?.first)

        #expect(track["name"] == nil)
        #expect(track["isMuted"] == nil)
        #expect(track["isHidden"] == nil)
        #expect(track["isLocked"] == nil)

        let flagged = try project.updatingTrack(
            editVideoTrackID(),
            in: editSequenceID(),
            name: "B-roll",
            isMuted: true,
            isHidden: true,
            isLocked: true
        )
        let flaggedData = try JSONEncoder().encode(flagged)
        let decoded = try JSONDecoder().decode(Project.self, from: flaggedData)
        let decodedTrack = try #require(decoded.sequences.first?.tracks.first)
        #expect(decodedTrack.name == "B-roll")
        #expect(decodedTrack.isMuted)
        #expect(decodedTrack.isHidden)
        #expect(decodedTrack.isLocked)
    }

    private var v1JSON: String {
        """
        {
          "schemaVersion": 1,
          "frameRate": { "num": 24, "den": 1 },
          "sequences": [
            {
              "id": "\(sequenceUUID)",
              "name": "Sequence 1",
              "tracks": [
                {
                  "id": "\(trackUUID)",
                  "kind": "video",
                  "clips": [
                    {
                      "id": "\(clipUUID)",
                      "assetID": "\(assetUUID)",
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
    }
}
