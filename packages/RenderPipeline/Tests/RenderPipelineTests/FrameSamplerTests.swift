import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Frame sampler")
struct FrameSamplerTests {
    @Test("samples the graded frame through the compositor")
    @MainActor
    func samplesGradedFrame() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-sampler-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("red.mov")
        try await TestMediaFactory.makeSolidVideo(at: sourceURL, color: .red)

        let assetID = AssetID()
        let range = try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 2)
        )
        let clip = try Clip(
            assetID: assetID,
            sourceRange: range,
            destRange: range,
            color: try ClipColorGrade(saturation: 0)
        )
        let track = try Track(kind: .video, clips: [clip])
        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Sampler", tracks: [track])
        )
        let settings = try RenderSettings(
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1)
        )

        let buffer = try await FrameSampler().bgraFrame(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: settings,
            at: .zero
        )
        let color = try pixel(in: buffer, column: 80, row: 60)
        expectColor(color, red: 54, green: 54, blue: 54, tolerance: 8)
    }
}
