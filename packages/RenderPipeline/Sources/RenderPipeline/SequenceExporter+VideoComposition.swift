import AVFoundation
import CoreGraphics
import Foundation
import TimelineCore

extension SequenceExporter {
    func makeVideoComposition(
        plan: CompositionPlan,
        composition: AVMutableComposition,
        assets: [AssetID: URL],
        settings: ExportSettings
    ) async throws -> AVMutableVideoComposition {
        guard let compositionTrack = composition.tracks(withMediaType: .video).first else {
            throw ExportError.emptyTimeline
        }
        // Layer instructions below carry the full orientation and fit, so the
        // composition track must not apply its preferred transform twice.
        compositionTrack.preferredTransform = .identity

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = CGSize(width: settings.width, height: settings.height)
        videoComposition.frameDuration = MediaTime.cmTime(
            try frameDuration(for: settings.frameRate)
        )

        var transforms: [CGAffineTransform] = []
        transforms.reserveCapacity(plan.videoSegments.count)
        for segment in plan.videoSegments {
            transforms.append(
                try await fittedTransform(
                    for: segment,
                    assets: assets,
                    renderSize: videoComposition.renderSize
                )
            )
        }
        videoComposition.instructions = makeInstructions(
            segments: plan.videoSegments,
            transforms: transforms,
            duration: plan.duration,
            track: compositionTrack
        )
        return videoComposition
    }

    private func frameDuration(for frameRate: RationalTime) throws -> RationalTime {
        do {
            return try RationalTime(num: frameRate.den, den: frameRate.num)
        } catch {
            throw ExportError.invalidFrameRate
        }
    }

    private func fittedTransform(
        for segment: CompositionSegment,
        assets: [AssetID: URL],
        renderSize: CGSize
    ) async throws -> CGAffineTransform {
        guard let url = assets[segment.assetID] else {
            throw RenderPipelineError.assetMissing(segment.assetID)
        }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw RenderPipelineError.noVideoTrack(segment.assetID)
        }
        let naturalSize = try await track.load(.naturalSize)
        let preferredTransform = try await track.load(.preferredTransform)
        return Self.fittedTransform(
            naturalSize: naturalSize,
            preferredTransform: preferredTransform,
            renderSize: renderSize
        )
    }

    /// Aspect-fits a source into the output frame and centers it. Exposed for
    /// tests because the math is easy to get subtly wrong.
    nonisolated static func fittedTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) -> CGAffineTransform {
        guard naturalSize.width > 0, naturalSize.height > 0 else {
            return .identity
        }
        let oriented = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let width = abs(oriented.width)
        let height = abs(oriented.height)
        guard width > 0, height > 0 else {
            return .identity
        }

        let scale = min(renderSize.width / width, renderSize.height / height)
        let scaled = preferredTransform.concatenating(
            CGAffineTransform(scaleX: scale, y: scale)
        )
        let scaledRect = CGRect(origin: .zero, size: naturalSize).applying(scaled)
        let translationX = (renderSize.width - scaledRect.width) / 2 - scaledRect.minX
        let translationY = (renderSize.height - scaledRect.height) / 2 - scaledRect.minY
        return scaled.concatenating(
            CGAffineTransform(translationX: translationX, y: translationY)
        )
    }

    private func makeInstructions(
        segments: [CompositionSegment],
        transforms: [CGAffineTransform],
        duration: RationalTime,
        track: AVAssetTrack
    ) -> [AVVideoCompositionInstructionProtocol] {
        var boundarySet = Set<RationalTime>([.zero, duration])
        for segment in segments {
            boundarySet.insert(segment.destRange.start)
            boundarySet.insert(segment.destRange.end)
        }
        let boundaries = boundarySet.sorted()

        var instructions: [AVMutableVideoCompositionInstruction] = []
        for index in 0..<(boundaries.count - 1) {
            let start = boundaries[index]
            let end = boundaries[index + 1]
            guard start < end, let interval = try? end - start else {
                continue
            }
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(
                start: MediaTime.cmTime(start),
                duration: MediaTime.cmTime(interval)
            )
            instruction.backgroundColor = CGColor(red: 0, green: 0, blue: 0, alpha: 1)

            if let segmentIndex = segments.firstIndex(where: {
                $0.destRange.start <= start && end <= $0.destRange.end
            }) {
                let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
                layer.setTransform(transforms[segmentIndex], at: .zero)
                instruction.layerInstructions = [layer]
            }
            instructions.append(instruction)
        }
        return instructions
    }
}
