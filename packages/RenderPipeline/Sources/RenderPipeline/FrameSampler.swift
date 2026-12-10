@preconcurrency import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import TimelineCore

/// Renders one BGRA frame from the same composition and Metal compositor used
/// by playback and export. Scopes and thumbnails can therefore read the
/// graded/keyed result instead of the raw source.
@MainActor
public final class FrameSampler {
    public init() {}

    public func bgraFrame(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: RenderSettings,
        at time: RationalTime
    ) async throws -> CVPixelBuffer {
        let build = try await AVCompositionBuilder().makeBuild(
            plan: plan,
            assets: assets
        )
        let videoComposition = RenderPlanBuilder.makeVideoComposition(
            build: build,
            plan: plan,
            settings: settings
        )
        let generator = AVAssetImageGenerator(asset: build.composition)
        generator.videoComposition = videoComposition
        generator.appliesPreferredTrackTransform = false
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        let result = try await generator.image(at: MediaTime.cmTime(time))
        return try Self.pixelBuffer(
            from: result.image,
            width: settings.width,
            height: settings.height
        )
    }

    private static func pixelBuffer(
        from image: CGImage,
        width: Int,
        height: Int
    ) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw RenderPipelineError.invalidRenderSettings
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard
            let base = CVPixelBufferGetBaseAddress(buffer),
            let context = CGContext(
                data: base,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(
            image,
            in: CGRect(x: 0, y: 0, width: width, height: height)
        )
        return buffer
    }
}
