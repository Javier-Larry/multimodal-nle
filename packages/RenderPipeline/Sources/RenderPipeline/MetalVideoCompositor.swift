// swiftlint:disable file_length type_body_length
@preconcurrency import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import TimelineCore

struct MetalRenderLayer: Sendable {
    let trackID: CMPersistentTrackID?
    let stillImage: CGImage?
    let imageKey: String?
    let transform: ClipTransform
    let blendMode: ClipBlendMode
    let preferredTransform: CGAffineTransform
    let animation: ClipAnimation?
    let clipStart: CMTime
    let color: ClipColorGrade
    let lut: LUTTable?
    let lutStrength: Float
    let chromaKey: ClipChromaKey?
    let secondary: ClipSecondaryGrade?
    let effects: [ClipEffect]
    let mask: MaskCoverage?

    func evaluatedTransform(at compositionTime: CMTime) -> ClipTransform {
        guard let animation else {
            return transform
        }
        let local = MediaTime.rationalTime(compositionTime - clipStart) ?? .zero
        return animation.transform(base: transform, at: local)
    }
}

struct MetalTransitionLayer: Sendable {
    let fromTrackID: CMPersistentTrackID?
    let toTrackID: CMPersistentTrackID?
    let fromStillImage: CGImage?
    let fromImageKey: String?
    let toStillImage: CGImage?
    let toImageKey: String?
    let fromPreferredTransform: CGAffineTransform
    let toPreferredTransform: CGAffineTransform
    let fromColor: ClipColorGrade
    let toColor: ClipColorGrade
    let fromLUT: LUTTable?
    let toLUT: LUTTable?
    let fromLUTStrength: Float
    let toLUTStrength: Float
    let fromChromaKey: ClipChromaKey?
    let toChromaKey: ClipChromaKey?
    let fromSecondary: ClipSecondaryGrade?
    let toSecondary: ClipSecondaryGrade?
    let fromEffects: [ClipEffect]
    let toEffects: [ClipEffect]
    let fromMask: MaskCoverage?
    let toMask: MaskCoverage?
    let kind: TransitionKind
    let start: CMTime
    let duration: CMTime

    func progress(at time: CMTime) -> Float {
        let total = CMTimeGetSeconds(duration)
        guard total > 0 else {
            return 1
        }
        let elapsed = CMTimeGetSeconds(CMTimeSubtract(time, start))
        return Float(min(max(elapsed / total, 0), 1))
    }
}

enum MetalInstructionLayer: Sendable {
    case video(MetalRenderLayer)
    case transition(MetalTransitionLayer)
}

/// Custom AVFoundation compositor. Preview and export both use this class, so
/// what the canvas shows and what the file contains come from one renderer.
final class MetalVideoCompositor: NSObject, AVVideoCompositing {
    private let queue = DispatchQueue(label: "com.multimodal.nle.metal-compositor")
    nonisolated(unsafe) private let renderer: MetalFrameRenderer?
    private let effectRenderer: MetalEffectRenderer?

    override init() {
        renderer = try? MetalFrameRenderer()
        effectRenderer = try? MetalEffectRenderer()
        super.init()
    }

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        Self.pixelBufferAttributes
    }

    // The protocol fixes this name; the identifier rule is not useful here.
    // swiftlint:disable:next identifier_name
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        Self.pixelBufferAttributes
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {
        _ = newRenderContext
    }

    func startRequest(_ asyncVideoCompositionRequest: AVAsynchronousVideoCompositionRequest) {
        queue.async { [weak self] in
            guard let self else {
                asyncVideoCompositionRequest.finish(
                    with: MetalCompositorError.rendererUnavailable
                )
                return
            }
            self.handle(asyncVideoCompositionRequest)
        }
    }

    func cancelAllPendingVideoCompositionRequests() {
        queue.sync {}
    }

    private func handle(_ request: AVAsynchronousVideoCompositionRequest) {
        guard
            let instruction = request.videoCompositionInstruction
                as? MetalCompositionInstruction
        else {
            request.finish(with: MetalCompositorError.invalidInstruction)
            return
        }
        guard
            let renderer,
            let destination = request.renderContext.newPixelBuffer()
        else {
            request.finish(with: MetalCompositorError.rendererUnavailable)
            return
        }

        do {
            try renderer.render(
                draws: makeDraws(from: instruction.layers, request: request),
                to: destination
            )
            request.finish(withComposedVideoFrame: destination)
        } catch {
            request.finish(with: error)
        }
    }

    private func makeDraws(
        from layers: [MetalInstructionLayer],
        request: AVAsynchronousVideoCompositionRequest
    ) -> [MetalDraw] {
        layers.compactMap { layer in
            switch layer {
            case let .video(video):
                videoDraw(video, request: request)
            case let .transition(transition):
                transitionDraw(transition, request: request)
            }
        }
    }

    // swiftlint:disable:next function_body_length
    private func videoDraw(
        _ layer: MetalRenderLayer,
        request: AVAsynchronousVideoCompositionRequest
    ) -> MetalDraw? {
        let transform = layer.evaluatedTransform(at: request.compositionTime)
        if let image = layer.stillImage {
            if !layer.effects.isEmpty,
                let buffer = Self.bgPixelBuffer(from: image),
                let rendered = effectRenderer.flatMap({ renderer in
                    try? renderer.apply(Self.frameEffects(layer.effects), to: buffer)
                }) {
                return .video(
                    MetalFrameLayer(
                        pixelBuffer: rendered,
                        transform: transform,
                        preferredTransform: layer.preferredTransform,
                        opacity: Float(transform.opacity),
                        blendMode: layer.blendMode,
                        color: layer.color,
                        lut: layer.lut,
                        lutStrength: layer.lutStrength,
                        chromaKey: layer.chromaKey,
                        secondary: layer.secondary,
                        mask: layer.mask
                    )
                )
            }
            return .video(
                MetalFrameLayer(
                    stillImage: image,
                    imageKey: layer.imageKey,
                    transform: transform,
                    preferredTransform: layer.preferredTransform,
                    opacity: Float(transform.opacity),
                    blendMode: layer.blendMode,
                    color: layer.color,
                    lut: layer.lut,
                    lutStrength: layer.lutStrength,
                    chromaKey: layer.chromaKey,
                    secondary: layer.secondary,
                    mask: layer.mask
                )
            )
        }
        guard
            let trackID = layer.trackID,
            let buffer = request.sourceFrame(byTrackID: trackID)
        else {
            return nil
        }
        let effected: CVPixelBuffer
        if !layer.effects.isEmpty,
            let rendered = effectRenderer.flatMap({ renderer in
                try? renderer.apply(Self.frameEffects(layer.effects), to: buffer)
            }) {
            effected = rendered
        } else {
            effected = buffer
        }
        return .video(
            MetalFrameLayer(
                pixelBuffer: effected,
                transform: transform,
                preferredTransform: layer.preferredTransform,
                opacity: Float(transform.opacity),
                blendMode: layer.blendMode,
                color: layer.color,
                lut: layer.lut,
                lutStrength: layer.lutStrength,
                chromaKey: layer.chromaKey,
                secondary: layer.secondary,
                mask: layer.mask
            )
        )
    }

    static func frameEffects(_ effects: [ClipEffect]) -> [FrameEffect] {
        effects.map { effect in
            switch effect.kind {
            case .blur:
                .blur(radius: effect.amount)
            case .sharpen:
                .sharpen(amount: effect.amount)
            case .glow:
                .glow(radius: effect.amount, intensity: effect.intensity)
            case .vignette:
                .vignette(strength: effect.amount)
            case .grain:
                .grain(
                    intensity: effect.amount,
                    seed: UInt32(clamping: effect.seed)
                )
            case .pixelate:
                .pixelate(blockSize: Int(effect.amount.rounded()))
            case .halftone:
                .halftone(cellSize: effect.amount, angle: effect.angle)
            case .edgeDetect:
                .edgeDetect(strength: effect.amount)
            case .chromaticAberration:
                .chromaticAberration(offset: effect.amount)
            }
        }
    }

    /// Rasterises a still/text layer to a 32BGRA buffer so the same effect
    /// kernels apply to photos and titles as to video.
    private static func bgPixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var buffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        guard
            CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                attributes as CFDictionary,
                &buffer
            ) == kCVReturnSuccess,
            let buffer
        else {
            return nil
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer),
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue
            )
        else {
            return nil
        }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    private func transitionDraw(
        _ layer: MetalTransitionLayer,
        request: AVAsynchronousVideoCompositionRequest
    ) -> MetalDraw? {
        let rawFrom = layer.fromTrackID.flatMap {
            request.sourceFrame(byTrackID: $0)
        }
        let rawTo = layer.toTrackID.flatMap {
            request.sourceFrame(byTrackID: $0)
        }
        let fromBuffer = rawFrom.flatMap { raw -> CVPixelBuffer? in
            guard !layer.fromEffects.isEmpty, let effectRenderer else { return raw }
            return (try? effectRenderer.apply(Self.frameEffects(layer.fromEffects), to: raw)) ?? raw
        }
        let toBuffer = rawTo.flatMap { raw -> CVPixelBuffer? in
            guard !layer.toEffects.isEmpty, let effectRenderer else { return raw }
            return (try? effectRenderer.apply(Self.frameEffects(layer.toEffects), to: raw)) ?? raw
        }
        guard
            fromBuffer != nil || layer.fromStillImage != nil,
            toBuffer != nil || layer.toStillImage != nil
        else {
            return nil
        }
        return .transition(
            MetalTransitionFrame(
                fromBuffer: fromBuffer,
                fromStillImage: layer.fromStillImage,
                fromImageKey: layer.fromImageKey,
                toBuffer: toBuffer,
                toStillImage: layer.toStillImage,
                toImageKey: layer.toImageKey,
                fromPreferredTransform: layer.fromPreferredTransform,
                toPreferredTransform: layer.toPreferredTransform,
                fromColor: layer.fromColor,
                toColor: layer.toColor,
                fromLUT: layer.fromLUT,
                toLUT: layer.toLUT,
                fromLUTStrength: layer.fromLUTStrength,
                toLUTStrength: layer.toLUTStrength,
                fromChromaKey: layer.fromChromaKey,
                toChromaKey: layer.toChromaKey,
                fromSecondary: layer.fromSecondary,
                toSecondary: layer.toSecondary,
                fromMask: layer.fromMask,
                toMask: layer.toMask,
                kind: layer.kind,
                progress: layer.progress(at: request.compositionTime)
            )
        )
    }

    private static let pixelBufferAttributes: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: [
            NSNumber(value: kCVPixelFormatType_32BGRA)
        ],
        kCVPixelBufferMetalCompatibilityKey as String: true
    ]
}

enum MetalCompositorError: Error {
    case rendererUnavailable
    case invalidInstruction
}

final class MetalCompositionInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening: Bool
    nonisolated(unsafe) let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let layers: [MetalInstructionLayer]

    init(
        timeRange: CMTimeRange,
        layers: [MetalInstructionLayer],
        baseTrackID: CMPersistentTrackID?
    ) {
        self.timeRange = timeRange
        self.layers = layers
        self.containsTweening = layers.contains { layer in
            switch layer {
            case .transition:
                return true
            case let .video(video):
                return video.animation != nil
            }
        }
        var sourceIDs: [NSValue] = layers.flatMap { layer -> [NSValue] in
            switch layer {
            case let .video(video):
                video.trackID.map { [NSNumber(value: $0)] } ?? []
            case let .transition(transition):
                [transition.fromTrackID, transition.toTrackID]
                    .compactMap { $0 }
                    .map { NSNumber(value: $0) }
            }
        }
        if let baseTrackID {
            sourceIDs.append(NSNumber(value: baseTrackID))
        }
        self.requiredSourceTrackIDs = sourceIDs
        super.init()
    }
}
// swiftlint:enable file_length type_body_length
