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
        let directory = try makePreviewDirectory("nle-preview")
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

    @Test("preview carries speed audio, fades, and animation")
    @MainActor
    func previewCarriesMotionAndAudio() async throws {
        let directory = try makePreviewDirectory("nle-preview-motion")
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeVideoWithAudio(
            at: sourceURL,
            duration: 1
        )
        let assetID = AssetID()
        let clip = try animatedSpeedClip(assetID: assetID)
        let plan = try CompositionPlan.make(
            sequence: try Sequence(
                name: "Preview",
                tracks: [try Track(kind: .video, clips: [clip])]
            )
        )
        let item = try await AVCompositionBuilder().makePlayerItem(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: RenderSettings.previewHD
        )

        #expect(item.audioMix != nil)
        #expect(item.audioTimePitchAlgorithm == .spectral)
        let instructions = try #require(item.videoComposition?.instructions)
        let tweening = instructions.compactMap {
            $0 as? MetalCompositionInstruction
        }
        #expect(tweening.contains { $0.containsTweening })
    }

    private func makePreviewDirectory(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    private func animatedSpeedClip(assetID: AssetID) throws -> Clip {
        let source = try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        )
        let destination = try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 2)
        )
        let animation = try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(
                            time: RationalTime(num: 1, den: 2),
                            value: 1
                        )
                    ]
                )
            ]
        )
        return try Clip(
            assetID: assetID,
            sourceRange: source,
            destRange: destination,
            speed: try ClipSpeed(num: 2, den: 1),
            animation: animation,
            audio: try ClipAudioSettings(
                fadeIn: RationalTime(num: 1, den: 10)
            )
        )
    }
}
