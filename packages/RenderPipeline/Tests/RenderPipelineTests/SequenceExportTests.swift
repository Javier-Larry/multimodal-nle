import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Sequence export audio")
struct SequenceExportTests {
    @Test("exports video with the audio embedded in the source")
    @MainActor
    func exportsEmbeddedAudio() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeVideoWithAudio(at: sourceURL)
        let outputURL = directory.appendingPathComponent("output.mp4")

        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: exportHalfSecond(),
            destRange: exportHalfSecond()
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Export", tracks: [track])
        let plan = try CompositionPlan.make(sequence: sequence)
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )

        var updates: [Double] = []
        let exporter = SequenceExporter()
        let result = try await exporter.export(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: settings,
            progress: { updates.append($0) }
        )

        #expect(result.url == outputURL)
        #expect(result.fileSize > 0)
        #expect(updates.last == 1)

        let exported = AVURLAsset(url: outputURL)
        let videoTracks = try await exported.loadTracks(withMediaType: .video)
        let audioTracks = try await exported.loadTracks(withMediaType: .audio)
        #expect(videoTracks.count == 1)
        #expect(audioTracks.count == 1)

        let naturalSize = try await videoTracks[0].load(.naturalSize)
        #expect(Int(naturalSize.width) == 160)
        #expect(Int(naturalSize.height) == 120)

        let duration = try await exported.load(.duration)
        #expect(abs(CMTimeGetSeconds(duration) - 0.5) < 0.2)
    }

    @Test("embedded audio and an audio track are mixed into one output track")
    @MainActor
    func mixesEmbeddedAndAudioTrack() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-mix-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeVideoWithAudio(at: sourceURL)
        let outputURL = directory.appendingPathComponent("mixed.mp4")

        let assetID = AssetID()
        let videoClip = try Clip(
            assetID: assetID,
            sourceRange: exportHalfSecond(),
            destRange: exportHalfSecond()
        )
        let audioClip = try Clip(
            assetID: assetID,
            sourceRange: exportHalfSecond(),
            destRange: exportHalfSecond()
        )
        let sequence = try Sequence(
            name: "Mixed",
            tracks: [
                try Track(kind: .video, clips: [videoClip]),
                try Track(kind: .audio, clips: [audioClip])
            ]
        )
        let plan = try CompositionPlan.make(sequence: sequence)
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )

        let result = try await SequenceExporter().export(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: settings
        )

        #expect(result.fileSize > 0)
        let exported = AVURLAsset(url: outputURL)
        let audioTracks = try await exported.loadTracks(withMediaType: .audio)
        #expect(audioTracks.count == 1)
    }

    @Test("a silent source exports without an empty audio track")
    @MainActor
    func exportsSilentSource() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-silent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("silent.mov")
        try await TestMediaFactory.makeVideoWithoutAudio(at: sourceURL)
        let outputURL = directory.appendingPathComponent("silent-out.mp4")

        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: exportHalfSecond(),
            destRange: exportHalfSecond()
        )
        let track = try Track(kind: .video, clips: [clip])
        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Silent", tracks: [track])
        )
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )

        let result = try await SequenceExporter().export(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: settings
        )

        #expect(result.fileSize > 0)
        let exported = AVURLAsset(url: outputURL)
        #expect(try await exported.loadTracks(withMediaType: .audio).isEmpty)
    }
}
