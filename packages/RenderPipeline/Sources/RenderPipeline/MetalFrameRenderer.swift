import CoreVideo
import Metal
import TimelineCore

enum MetalRenderError: Error {
    case deviceUnavailable
    case shaderCompilationFailed
    case pipelineCreationFailed
    case textureCreationFailed
    case commandBufferFailed
}

struct MetalFrameLayer {
    let pixelBuffer: CVPixelBuffer
    let transform: ClipTransform
    let preferredTransform: CGAffineTransform
    let opacity: Float
    let blendMode: ClipBlendMode
}

struct MetalTransitionFrame {
    let fromBuffer: CVPixelBuffer
    let toBuffer: CVPixelBuffer
    let fromPreferredTransform: CGAffineTransform
    let toPreferredTransform: CGAffineTransform
    let kind: TransitionKind
    let progress: Float
}

enum MetalDraw {
    case video(MetalFrameLayer)
    case transition(MetalTransitionFrame)
}

extension TransitionKind {
    var renderIndex: Int32 {
        switch self {
        case .crossDissolve:
            0
        case .wipe:
            1
        case .slide:
            2
        }
    }
}

/// Draws one frame of layered video into a BGRA pixel buffer.
///
/// Kept independent from AVFoundation so the shader path can be tested with
/// synthetic pixel buffers, then reused by `MetalVideoCompositor`.
final class MetalFrameRenderer {
    let queue: MTLCommandQueue
    let sampler: MTLSamplerState
    let pipelines: [ClipBlendMode: MTLRenderPipelineState]
    let transitionPipeline: MTLRenderPipelineState
    let textureCache: CVMetalTextureCache

    init() throws {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue()
        else {
            throw MetalRenderError.deviceUnavailable
        }
        let functions = try MetalShaderLibrary.makeFunctions(device: device)
        self.queue = queue
        self.pipelines = try Self.makePipelines(
            device: device,
            functions: functions
        )
        self.transitionPipeline = try Self.makeTransitionPipeline(
            device: device,
            functions: functions
        )
        self.sampler = try Self.makeSampler(device: device)
        self.textureCache = try Self.makeTextureCache(device: device)
    }

    func render(layers: [MetalFrameLayer], to destination: CVPixelBuffer) throws {
        try render(draws: layers.map { .video($0) }, to: destination)
    }

    func render(draws: [MetalDraw], to destination: CVPixelBuffer) throws {
        let width = CVPixelBufferGetWidth(destination)
        let height = CVPixelBufferGetHeight(destination)
        guard width > 0, height > 0 else {
            throw MetalRenderError.textureCreationFailed
        }

        let (commandBuffer, encoder) = try makeEncoder(
            destination: destination,
            width: width,
            height: height
        )
        let renderSize = CGSize(width: width, height: height)
        var retainedTextures: [CVMetalTexture] = []
        for draw in draws {
            switch draw {
            case let .video(layer):
                drawVideo(
                    layer,
                    encoder: encoder,
                    renderSize: renderSize,
                    retainedTextures: &retainedTextures
                )
            case let .transition(frame):
                drawTransition(
                    frame,
                    encoder: encoder,
                    renderSize: renderSize,
                    retainedTextures: &retainedTextures
                )
            }
        }
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        _ = retainedTextures

        guard commandBuffer.status == .completed else {
            throw MetalRenderError.commandBufferFailed
        }
    }

    private func makeEncoder(
        destination: CVPixelBuffer,
        width: Int,
        height: Int
    ) throws -> (MTLCommandBuffer, MTLRenderCommandEncoder) {
        let destinationTexture = try makeTexture(
            from: destination,
            width: width,
            height: height
        ).metal
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = destinationTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: 0,
            green: 0,
            blue: 0,
            alpha: 1
        )
        guard
            let commandBuffer = queue.makeCommandBuffer(),
            let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass)
        else {
            throw MetalRenderError.commandBufferFailed
        }
        return (commandBuffer, encoder)
    }
}

private extension MetalFrameRenderer {
    static func makePipelines(
        device: MTLDevice,
        functions: ShaderFunctions
    ) throws -> [ClipBlendMode: MTLRenderPipelineState] {
        var pipelines: [ClipBlendMode: MTLRenderPipelineState] = [:]
        for mode in ClipBlendMode.allCases {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = functions.vertex
            descriptor.fragmentFunction = functions.fragment
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            MetalShaderLibrary.configureBlend(
                descriptor.colorAttachments[0],
                mode: mode
            )
            do {
                pipelines[mode] = try device.makeRenderPipelineState(
                    descriptor: descriptor
                )
            } catch {
                throw MetalRenderError.pipelineCreationFailed
            }
        }
        return pipelines
    }

    static func makeTransitionPipeline(
        device: MTLDevice,
        functions: ShaderFunctions
    ) throws -> MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = functions.vertex
        descriptor.fragmentFunction = functions.transition
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        MetalShaderLibrary.configureBlend(
            descriptor.colorAttachments[0],
            mode: .normal
        )
        do {
            return try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw MetalRenderError.pipelineCreationFailed
        }
    }

    static func makeSampler(device: MTLDevice) throws -> MTLSamplerState {
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
            throw MetalRenderError.deviceUnavailable
        }
        return sampler
    }

    static func makeTextureCache(device: MTLDevice) throws -> CVMetalTextureCache {
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        guard let cache else {
            throw MetalRenderError.textureCreationFailed
        }
        return cache
    }
}
