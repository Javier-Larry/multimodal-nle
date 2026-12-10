import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func halfSecond() throws -> TimeRange {
    try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 2)
    )
}

private func gapPlan(assetID: AssetID) throws -> CompositionPlan {
    let quarter = try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 4)
    )
    let clips = [
        try Clip(assetID: assetID, sourceRange: quarter, destRange: quarter),
        try Clip(
            assetID: assetID,
            sourceRange: quarter,
            destRange: try TimeRange(
                start: RationalTime(num: 1, den: 2),
                end: RationalTime(num: 3, den: 4)
            )
        )
    ]
    let track = try Track(kind: .video, clips: clips)
    return try CompositionPlan.make(
        sequence: try Sequence(name: "Gap", tracks: [track])
    )
}

@Suite("Export settings")
struct ExportSettingsTests {
    @Test("platform presets use the expected container and size")
    func presets() throws {
        let url = URL(fileURLWithPath: "/tmp/preset.mp4")

        let douyin = try ExportPreset.douyinVertical.settings(outputURL: url)
        #expect(douyin.codec == .h264)
        #expect(douyin.width == 1080)
        #expect(douyin.height == 1920)
        #expect(douyin.frameRate == (try RationalTime(num: 30, den: 1)))

        let archive = try ExportPreset.proResArchive.settings(outputURL: url)
        #expect(archive.codec == .proRes422)
        #expect(archive.width == 1920)
        #expect(archive.codec.fileExtension == "mov")
    }

    @Test("odd dimensions are rejected")
    func rejectsOddDimensions() {
        #expect(throws: ExportError.self) {
            _ = try ExportSettings(
                codec: .h264,
                width: 1919,
                height: 1080,
                frameRate: ExportPreset.defaultFrameRate,
                outputURL: URL(fileURLWithPath: "/tmp/odd.mp4")
            )
        }
    }

    @Test("a zero frame rate is rejected")
    func rejectsZeroFrameRate() {
        #expect(throws: ExportError.self) {
            _ = try ExportSettings(
                codec: .h264,
                width: 1920,
                height: 1080,
                frameRate: .zero,
                outputURL: URL(fileURLWithPath: "/tmp/zero.mp4")
            )
        }
    }

    @Test("landscape is letterboxed into a portrait frame")
    func letterboxesLandscape() {
        let transform = SequenceExporter.fittedTransform(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: .identity,
            renderSize: CGSize(width: 1080, height: 1920)
        )
        let rect = CGRect(
            origin: .zero,
            size: CGSize(width: 1920, height: 1080)
        ).applying(transform)

        #expect(abs(rect.width - 1080) < 0.01)
        #expect(abs(rect.height - 607.5) < 0.01)
        #expect(abs(rect.minX) < 0.01)
        #expect(abs(rect.minY - 656.25) < 0.01)
    }

    @Test("a rotated source is fitted after rotation")
    func fitsRotatedSource() {
        let rotation = CGAffineTransform(rotationAngle: .pi / 2)
        let transform = SequenceExporter.fittedTransform(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: rotation,
            renderSize: CGSize(width: 1080, height: 1920)
        )
        let rect = CGRect(
            origin: .zero,
            size: CGSize(width: 1920, height: 1080)
        ).applying(transform)

        #expect(abs(rect.width - 1080) < 0.01)
        #expect(abs(rect.height - 1920) < 0.01)
    }
}

@Suite("Sequence export")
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
            sourceRange: halfSecond(),
            destRange: halfSecond()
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
            sourceRange: halfSecond(),
            destRange: halfSecond()
        )
        let audioClip = try Clip(
            assetID: assetID,
            sourceRange: halfSecond(),
            destRange: halfSecond()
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
            sourceRange: halfSecond(),
            destRange: halfSecond()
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
            sourceRange: halfSecond(),
            destRange: halfSecond()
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
        let plan = try gapPlan(assetID: assetID)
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
