import EditTools
import Foundation
import Testing
@testable import AutoEdit

@Suite("Beat analyzer")
struct BeatAnalyzerTests {
    @Test("a click track yields the right tempo and a stable grid")
    func detectsClickTrack() async throws {
        let url = try makeTemporaryURL()
        try ClickTrack.write(url: url, seconds: 12, bpm: 128)

        let grid = try await BeatAnalyzer().analyze(url: url)

        #expect(abs(grid.bpm - 128) < 1.5)
        #expect(grid.beats.count >= 20)
        let first = try #require(grid.beats.first)
        // The grid may start on the first or the second detected hit; both are
        // within one beat of time zero.
        #expect(EditTime.seconds(first.time) >= 0)
        #expect(EditTime.seconds(first.time) <= 60.0 / 128 + 0.02)
        #expect(first.strength > 0.2)

        let gaps = zip(grid.beats.dropFirst(), grid.beats).map {
            EditTime.seconds($0.time) - EditTime.seconds($1.time)
        }
        let average = gaps.reduce(0, +) / Double(gaps.count)
        #expect(abs(average - 60.0 / 128) < 0.01)

        // The grid must not drift across the whole track.
        let last = try #require(grid.beats.last)
        let seconds = EditTime.seconds(last.time)
        let beatIndex = (seconds * 128 / 60).rounded()
        #expect(abs(seconds - beatIndex * 60 / 128) < 0.02)
    }

    @Test("missing and too-short audio is reported")
    func errors() async throws {
        let missing = URL(
            fileURLWithPath: "/tmp/autocut-missing-\(UUID().uuidString).wav"
        )
        await #expect(throws: BeatAnalyzerError.self) {
            _ = try await BeatAnalyzer().analyze(url: missing)
        }

        let short = try makeTemporaryURL()
        try ClickTrack.write(url: short, seconds: 0.5, bpm: 120)
        await #expect(throws: BeatAnalyzerError.audioTooShort) {
            _ = try await BeatAnalyzer().analyze(url: short)
        }
    }

    @Test("an image file has no audio track")
    func noAudioTrack() async throws {
        let url = try makeTemporaryURL().deletingLastPathComponent()
            .appendingPathComponent("not-audio.png")
        let bytes: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        try Data(bytes).write(to: url)

        await #expect(throws: BeatAnalyzerError.self) {
            _ = try await BeatAnalyzer().analyze(url: url)
        }
    }

    private func makeTemporaryURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("autocut-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory.appendingPathComponent("click.wav")
    }
}
