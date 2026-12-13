import Foundation
import RenderPipeline
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct TimelineDemoShellTests {
    @Test("pages, zoom, and assistant state start in editor defaults")
    func editorState() {
        let model = TimelineDemoModel()

        #expect(model.page == .edit)
        #expect(!model.showsAssistant)
        #expect(model.snappingEnabled)
        #expect(model.timelineZoom > 0)

        model.page = .color
        model.showsAssistant = true
        #expect(model.page == .color)
        #expect(model.showsAssistant)
    }

    @Test("track header controls toggle the addressed track")
    func trackControls() throws {
        let model = TimelineDemoModel()
        let track = try #require(model.videoTracks.first)

        model.toggleTrackMuted(track.id)
        #expect(model.tracks.first?.isMuted == true)
        model.toggleTrackHidden(track.id)
        #expect(model.tracks.first?.isHidden == true)
        model.toggleTrackLocked(track.id)
        #expect(model.tracks.first?.isLocked == true)
        model.toggleTrackLocked(track.id)
        #expect(model.tracks.first?.isLocked == false)
    }

    @Test("project save and load restore the sequence and close the browser")
    func projectRoundTrip() throws {
        let model = TimelineDemoModel()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-project-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Test.mnle")

        model.saveProject(to: url)
        #expect(model.projectURL == url)
        #expect(FileManager.default.fileExists(atPath: url.path))

        let loaded = TimelineDemoModel()
        loaded.loadProject(from: url)

        #expect(!loaded.isBrowsingProjects)
        #expect(loaded.sequenceID == model.sequenceID)
        #expect(loaded.tracks.count == model.tracks.count)
        #expect(loaded.allClips.count == model.allClips.count)
        #expect(!loaded.statusIsError)
    }

    @Test("new project closes the browser and resets the undo history")
    func newProject() {
        let model = TimelineDemoModel()
        model.isBrowsingProjects = true

        model.newProject()

        #expect(!model.isBrowsingProjects)
        #expect(!model.canUndo)
        #expect(model.page == .edit)
        #expect(model.allClips.count > 0)
    }

    @Test("appending an asset inserts a real clip and is undoable")
    func appendAsset() throws {
        let model = TimelineDemoModel()
        let assetID = AssetID()
        let duration = try RationalTime(num: 2, den: 1)
        model.assetURLs[assetID] = URL(fileURLWithPath: "/tmp/missing.mov")
        model.assetDurations[assetID] = duration

        model.appendAssetToTimeline(assetID)

        #expect(model.videoTracks.flatMap(\.clips).contains { $0.assetID == assetID })
        #expect(model.canUndo)
        model.undo()
        #expect(!model.videoTracks.flatMap(\.clips).contains { $0.assetID == assetID })
    }

    @Test("loading a project with a missing file exposes a relink entry")
    func missingAssetDetection() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-missing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Missing.mnle")
        let assetID = AssetID()
        let duration = try RationalTime(num: 2, den: 1)
        let range = try TimeRange(start: .zero, end: duration)
        let clip = try Clip(
            assetID: assetID,
            sourceRange: range,
            destRange: range
        )
        let sequence = try Sequence(
            name: "缺失素材",
            tracks: [try Track(kind: .video, clips: [clip])]
        )
        let project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        let ghost = AssetReference(
            id: assetID,
            url: directory.appendingPathComponent("gone.mov"),
            duration: duration
        )
        try ProjectDocumentStore.save(
            ProjectDocument(project: project, assets: [ghost]),
            to: url
        )

        let model = TimelineDemoModel()
        model.loadProject(from: url)

        #expect(model.missingAssetRefs.count == 1)
        #expect(model.missingAssetRefs.first?.displayName == "gone.mov")
        #expect(model.statusIsError)
    }
}
