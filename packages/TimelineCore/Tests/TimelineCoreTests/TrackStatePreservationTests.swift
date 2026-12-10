import Foundation
import Testing
@testable import TimelineCore

private func stateRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

private func stateTime(_ seconds: Int64) throws -> RationalTime {
    try RationalTime(num: seconds, den: 1)
}

private func makeStateProject() throws -> Project {
    let clip = try Clip(
        assetID: AssetID(),
        sourceRange: stateRange(0, 10),
        destRange: stateRange(0, 10)
    )
    let track = try Track(
        kind: .video,
        name: "Top layer",
        isMuted: true,
        isHidden: true,
        clips: [clip]
    )
    let sequence = try Sequence(name: "Track state", tracks: [track])
    return try Project(frameRate: RationalTime(num: 30, den: 1), sequences: [sequence])
}

private func firstTrack(of project: Project) throws -> Track {
    try #require(project.sequences.first?.tracks.first)
}

private func expectFlagsPreserved(_ project: Project) throws {
    let track = try firstTrack(of: project)

    #expect(track.name == "Top layer")
    #expect(track.isMuted)
    #expect(track.isHidden)
    #expect(!track.isLocked)
}

@Suite("Track state preservation")
struct TrackStatePreservationTests {
    @Test("split keeps track name and flags")
    func splitPreservesFlags() throws {
        let project = try makeStateProject()
        let clip = try #require(try firstTrack(of: project).clips.first)

        let updated = try project.splittingClip(clip.id, at: stateTime(4))

        try expectFlagsPreserved(updated)
    }

    @Test("insert keeps track name and flags")
    func insertPreservesFlags() throws {
        let project = try makeStateProject()
        let track = try firstTrack(of: project)
        let sequenceID = try #require(project.sequences.first?.id)

        let updated = try project.insertingClip(
            assetID: AssetID(),
            sourceRange: stateRange(0, 3),
            at: stateTime(20),
            in: sequenceID,
            track: track.id
        )

        try expectFlagsPreserved(updated)
    }

    @Test("overwrite keeps track name and flags")
    func overwritePreservesFlags() throws {
        let project = try makeStateProject()
        let track = try firstTrack(of: project)
        let sequenceID = try #require(project.sequences.first?.id)

        let updated = try project.overwritingClip(
            assetID: AssetID(),
            sourceRange: stateRange(0, 2),
            destRange: stateRange(2, 4),
            in: sequenceID,
            track: track.id
        )

        try expectFlagsPreserved(updated)
    }

    @Test("ripple delete keeps track name and flags")
    func rippleDeletePreservesFlags() throws {
        let project = try makeStateProject()
        let track = try firstTrack(of: project)
        let sequenceID = try #require(project.sequences.first?.id)

        let updated = try project.rippleDeletingRange(
            stateRange(2, 4),
            in: sequenceID,
            track: track.id
        )

        try expectFlagsPreserved(updated)
    }

    @Test("trim keeps track name and flags")
    func trimPreservesFlags() throws {
        let project = try makeStateProject()
        let clip = try #require(try firstTrack(of: project).clips.first)

        let updated = try project.trimmingClip(
            clip.id,
            sourceRange: stateRange(0, 8),
            destRange: stateRange(0, 8)
        )

        try expectFlagsPreserved(updated)
    }

    @Test("slip keeps track name and flags")
    func slipPreservesFlags() throws {
        let project = try makeStateProject()
        let clip = try #require(try firstTrack(of: project).clips.first)

        let updated = try project.slippingClip(clip.id, by: stateTime(1))

        try expectFlagsPreserved(updated)
    }

    @Test("slide keeps track name and flags")
    func slidePreservesFlags() throws {
        let project = try makeStateProject()
        let clip = try #require(try firstTrack(of: project).clips.first)

        let updated = try project.slidingClip(clip.id, to: stateTime(5))

        try expectFlagsPreserved(updated)
    }
}
