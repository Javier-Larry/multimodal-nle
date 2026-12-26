import Foundation
import Testing
import TimelineCore
@testable import Interchange

private func subtitleRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: RationalTime(num: start, den: 1), end: RationalTime(num: end, den: 1))
}

@Suite("Subtitle export")
struct SubtitleExporterTests {
    private func makeProject() throws -> Project {
        let first = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: try ClipText(content: "你好\n世界"),
            sourceRange: try subtitleRange(0, 2),
            destRange: try subtitleRange(1, 3)
        )
        let second = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: try ClipText(content: "第二句"),
            sourceRange: try TimeRange(
                start: .zero,
                end: try RationalTime(num: 7, den: 4)
            ),
            destRange: try TimeRange(
                start: try RationalTime(num: 7, den: 2),
                end: try RationalTime(num: 21, den: 4)
            )
        )
        let video = try Clip(
            assetID: AssetID(),
            sourceRange: try subtitleRange(0, 10),
            destRange: try subtitleRange(0, 10)
        )
        let textTrack = try Track(kind: .video, clips: [first, second])
        let videoTrack = try Track(kind: .video, clips: [video])
        return try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [try Sequence(name: "Subs", tracks: [videoTrack, textTrack])]
        )
    }

    @Test("SRT lists text clips in time order and ignores media")
    func srt() throws {
        let project = try makeProject()
        let output = try SubtitleExporter.srt(project: project)
        let expected = """
        1
        00:00:01,000 --> 00:00:03,000
        你好
        世界

        2
        00:00:03,500 --> 00:00:05,250
        第二句

        """
        #expect(output == expected)
    }

    @Test("WebVTT uses a dot separator and a header")
    func vtt() throws {
        let project = try makeProject()
        let output = try SubtitleExporter.vtt(project: project)
        #expect(output.hasPrefix("WEBVTT\n\n"))
        #expect(output.contains("00:00:01.000 --> 00:00:03.000"))
        #expect(output.contains("00:00:03.500 --> 00:00:05.250"))
    }

    @Test("timestamps carry hours and clamp negatives")
    func timestamps() {
        #expect(SubtitleExporter.timestamp(3661.5, separator: ",") == "01:01:01,500")
        #expect(SubtitleExporter.timestamp(-5, separator: ".") == "00:00:00.000")
    }

    @Test("missing sequences are rejected")
    func missingSequence() throws {
        let project = try makeProject()
        #expect(throws: OTIOError.sequenceNotFound) {
            _ = try SubtitleExporter.srt(project: project, sequenceID: SequenceID())
        }
    }
}
