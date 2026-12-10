import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Preview composition")
struct PreviewCompositionTests {
    @Test("preview uses the same Metal compositor as export")
    @MainActor
    func previewUsesMetalCompositor() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-preview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.mov")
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
            transform: ClipTransform(scale: 0.5)
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Preview", tracks: [track])
        let plan = try CompositionPlan.make(sequence: sequence)
        let item = try await AVCompositionBuilder().makePlayerItem(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: RenderSettings.previewHD
        )

        #expect(item.videoComposition != nil)
        #expect(
            item.videoComposition?.customVideoCompositorClass
                == MetalVideoCompositor.self
        )
        #expect(!(item.videoComposition?.instructions.isEmpty ?? true))
    }
}
