import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Export validation")
struct ExportValidationTests {
    @Test("an empty plan is rejected before touching the output")
    @MainActor
    func rejectsEmptyPlan() async throws {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("empty-\(UUID().uuidString).mp4")
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )
        let plan = CompositionPlan(videoSegments: [], duration: .zero)
        let exporter = SequenceExporter()

        await #expect(throws: ExportError.emptyTimeline) {
            _ = try await exporter.export(
                plan: plan,
                assets: [:],
                settings: settings
            )
        }
        #expect(!FileManager.default.fileExists(atPath: outputURL.path))
    }

    @Test("a missing asset fails without leaving a partial file")
    @MainActor
    func rejectsMissingAsset() async throws {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).mp4")
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: exportHalfSecond(),
            destRange: exportHalfSecond()
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Missing", tracks: [track])
        let plan = try CompositionPlan.make(sequence: sequence)
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )
        let exporter = SequenceExporter()

        await #expect(throws: RenderPipelineError.assetMissing(assetID)) {
            _ = try await exporter.export(
                plan: plan,
                assets: [:],
                settings: settings
            )
        }
        #expect(!FileManager.default.fileExists(atPath: outputURL.path))
    }

    @Test("export keeps gaps black and the full duration")
    @MainActor
    func exportsGaps() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-gap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeVideoWithAudio(at: sourceURL)
        let outputURL = directory.appendingPathComponent("gap.mp4")

        let assetID = AssetID()
        let plan = try exportGapPlan(assetID: assetID)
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

        #expect(result.duration == (try RationalTime(num: 3, den: 4)))
        let exported = AVURLAsset(url: outputURL)
        let duration = try await exported.load(.duration)
        #expect(abs(CMTimeGetSeconds(duration) - 0.75) < 0.2)
    }
}
