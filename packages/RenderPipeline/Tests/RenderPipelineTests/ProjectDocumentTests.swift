import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func documentRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func makeDocumentProject(assetID: AssetID) throws -> Project {
    let clip = try Clip(
        assetID: assetID,
        sourceRange: documentRange(0, 4),
        destRange: documentRange(0, 4)
    )
    let track = try Track(kind: .video, clips: [clip])
    let sequence = try Sequence(name: "Document", tracks: [track])
    return try Project(frameRate: RationalTime(num: 30, den: 1), sequences: [sequence])
}

private func makeDocument(
    project: Project,
    assetID: AssetID,
    mediaURL: URL
) -> ProjectDocument {
    ProjectDocument(
        project: project,
        assetURLs: [assetID: mediaURL],
        modifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
}

private func makeTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("nle-document-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite("Project document")
struct ProjectDocumentTests {
    @Test("saves and reloads a project with its media")
    func roundTrip() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let mediaURL = directory.appendingPathComponent("clip.mov")
        try Data("media".utf8).write(to: mediaURL)
        let assetID = AssetID()
        let project = try makeDocumentProject(assetID: assetID)
        let document = makeDocument(
            project: project,
            assetID: assetID,
            mediaURL: mediaURL
        )
        let documentURL = directory.appendingPathComponent("project.mnle")

        try ProjectDocumentStore.save(document, to: documentURL)
        let loaded = try ProjectDocumentStore.load(from: documentURL)

        #expect(loaded.document.formatVersion == ProjectDocument.currentFormatVersion)
        #expect(loaded.document.project == project)
        #expect(loaded.document.assets.count == 1)
        #expect(loaded.document.assets[0].displayName == "clip.mov")
        #expect(loaded.document.assets[0].path == mediaURL.path)
        #expect(loaded.missingAssets.isEmpty)
        #expect(
            loaded.assets[assetID]?.resolvingSymlinksInPath().path
                == mediaURL.resolvingSymlinksInPath().path
        )
    }

    @Test("missing media is reported instead of failing the load")
    func reportsMissingMedia() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let mediaURL = directory.appendingPathComponent("gone.mov")
        try Data("media".utf8).write(to: mediaURL)
        let assetID = AssetID()
        let document = makeDocument(
            project: try makeDocumentProject(assetID: assetID),
            assetID: assetID,
            mediaURL: mediaURL
        )
        let documentURL = directory.appendingPathComponent("project.mnle")
        try ProjectDocumentStore.save(document, to: documentURL)
        try FileManager.default.removeItem(at: mediaURL)

        let loaded = try ProjectDocumentStore.load(from: documentURL)

        #expect(loaded.assets.isEmpty)
        #expect(loaded.missingAssets == [assetID])
    }

    @Test("saving again replaces the previous document atomically")
    func overwritesDocument() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let firstURL = directory.appendingPathComponent("first.mov")
        let secondURL = directory.appendingPathComponent("second.mov")
        try Data("first".utf8).write(to: firstURL)
        try Data("second".utf8).write(to: secondURL)
        let firstAsset = AssetID()
        let secondAsset = AssetID()
        let documentURL = directory.appendingPathComponent("project.mnle")

        try ProjectDocumentStore.save(
            makeDocument(
                project: try makeDocumentProject(assetID: firstAsset),
                assetID: firstAsset,
                mediaURL: firstURL
            ),
            to: documentURL
        )
        try ProjectDocumentStore.save(
            makeDocument(
                project: try makeDocumentProject(assetID: secondAsset),
                assetID: secondAsset,
                mediaURL: secondURL
            ),
            to: documentURL
        )

        let loaded = try ProjectDocumentStore.load(from: documentURL)
        #expect(loaded.document.assets.first?.displayName == "second.mov")
        #expect(loaded.assets[secondAsset] != nil)
    }

    @Test("an unsupported document version is rejected")
    func rejectsUnsupportedVersion() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("future.mnle")
        let json = """
        {
          "formatVersion": 99,
          "project": {},
          "assets": [],
          "modifiedAt": 0
        }
        """
        try Data(json.utf8).write(to: url)

        #expect(throws: ProjectDocumentError.unsupportedFormatVersion(99)) {
            _ = try ProjectDocumentStore.load(from: url)
        }
    }

    @Test("malformed JSON is reported as an invalid document")
    func rejectsMalformedDocument() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("broken.mnle")
        try Data("not json".utf8).write(to: url)

        #expect(throws: ProjectDocumentError.invalidDocument) {
            _ = try ProjectDocumentStore.load(from: url)
        }
    }

    @Test("an unreadable path is reported distinctly")
    func rejectsUnreadablePath() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).mnle")

        #expect(throws: ProjectDocumentError.unreadable(url)) {
            _ = try ProjectDocumentStore.load(from: url)
        }
    }
}
