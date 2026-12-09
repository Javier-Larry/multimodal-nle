import AppUI
import Testing
import TimelineCore

@MainActor
struct TimelineDemoTrackTests {
    @Test("adding a video track puts it on top and selects it")
    func addsVideoTrack() {
        let model = TimelineDemoModel()
        let originalCount = model.tracks.count

        model.addTrack(.video)

        #expect(model.tracks.count == originalCount + 1)
        #expect(model.tracks.first?.kind == .video)
        #expect(model.tracks.first?.clips.isEmpty == true)
        #expect(model.selectedTrackID == model.tracks.first?.id)
        #expect(model.canUndo)
    }

    @Test("adding an audio track appends it and selects it")
    func addsAudioTrack() {
        let model = TimelineDemoModel()

        model.addTrack(.audio)

        #expect(model.tracks.last?.kind == .audio)
        #expect(model.selectedTrackID == model.tracks.last?.id)
    }

    @Test("insert targets the selected video track")
    func insertTargetsSelectedTrack() throws {
        let model = TimelineDemoModel()
        let baseTrackID = model.videoTrackID
        model.addTrack(.video)
        let newTrackID = try #require(model.selectedTrackID)
        model.setEditTime(2)

        model.operation = .insert
        model.apply()

        #expect(model.clips(in: newTrackID).count == 1)
        #expect(model.clips(in: baseTrackID).count == 3)
        #expect(model.statusIsError == false)
    }

    @Test("removing an empty track falls back to the first track")
    func removesEmptyTrack() throws {
        let model = TimelineDemoModel()
        model.addTrack(.video)
        let addedID = try #require(model.selectedTrackID)

        model.removeSelectedTrack()

        #expect(!model.tracks.contains { $0.id == addedID })
        #expect(model.selectedTrackID == model.tracks.first?.id)
        #expect(model.statusIsError == false)
    }

    @Test("removing a track with clips is rejected")
    func rejectsRemovingUsedTrack() {
        let model = TimelineDemoModel()
        model.selectTrack(model.videoTrackID)

        model.removeSelectedTrack()

        #expect(model.statusIsError)
        #expect(model.tracks.contains { $0.id == model.videoTrackID })
    }

    @Test("locking a track blocks edits and reports an error")
    func lockBlocksEdits() {
        let model = TimelineDemoModel()
        model.selectTrack(model.videoTrackID)
        model.toggleTrackLocked()
        #expect(model.selectedTrack?.isLocked == true)

        model.setEditTime(2)
        model.operation = .insert
        model.apply()

        #expect(model.statusIsError)
        #expect(model.statusMessage.contains("锁定"))
        #expect(model.clips(in: model.videoTrackID).count == 3)
    }

    @Test("mute and hide flags toggle on the selected track")
    func togglesFlags() {
        let model = TimelineDemoModel()
        model.selectTrack(model.audioTrackID)

        model.toggleTrackMuted()
        #expect(model.selectedTrack?.isMuted == true)

        model.selectTrack(model.videoTrackID)
        model.toggleTrackHidden()
        #expect(model.selectedTrack?.isHidden == true)
    }

    @Test("track labels number video downward and audio upward")
    func trackLabels() {
        let model = TimelineDemoModel()
        model.addTrack(.video)
        model.addTrack(.audio)

        let labels = model.tracks.map { TrackLabeling.label(for: $0, in: model.tracks) }
        #expect(labels == ["V2", "V1", "A1", "A2"])
    }

    @Test("M1 tools work on an added video track without touching V1")
    func m1ToolsOnAddedTrack() throws {
        let model = TimelineDemoModel()
        model.addTrack(.video)
        let addedTrackID = try #require(model.selectedTrackID)
        let baseCount = model.clips(in: model.videoTrackID).count

        model.setEditTime(2)
        model.operation = .insert
        model.apply()
        #expect(model.clips(in: addedTrackID).count == 1)

        let clipID = try #require(model.clips(in: addedTrackID).first?.id)
        model.splitClip(clipID, at: 3)
        #expect(model.clips(in: addedTrackID).count == 2)

        model.selectClip(clipID)
        let sourceBefore = try #require(model.clips(in: addedTrackID).first?.sourceRange)
        #expect(model.slipSelectedClip(by: 1))
        #expect(model.clips(in: addedTrackID).first?.sourceRange != sourceBefore)
        #expect(model.clips(in: model.videoTrackID).count == baseCount)
    }
}
