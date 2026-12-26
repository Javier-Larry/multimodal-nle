// swiftlint:disable file_length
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
    let pixelBuffer: CVPixelBuffer?
    let stillImage: CGImage?
    let imageKey: String?
    let transform: ClipTransform
    let preferredTransform: CGAffineTransform
    let opacity: Float
    let blendMode: ClipBlendMode
    let color: ClipColorGrade
    let lut: LUTTable?
    let lutStrength: Float
    let chromaKey: ClipChromaKey?
    let secondary: ClipSecondaryGrade?
    let mask: MaskCoverage?

    init(
        pixelBuffer: CVPixelBuffer,
        transform: ClipTransform,
        preferredTransform: CGAffineTransform,
        opacity: Float,
        blendMode: ClipBlendMode,
        color: ClipColorGrade = .identity,
        lut: LUTTable? = nil,
        lutStrength: Float = 1,
        chromaKey: ClipChromaKey? = nil,
        secondary: ClipSecondaryGrade? = nil,
        mask: MaskCoverage? = nil
    ) {
        self.pixelBuffer = pixelBuffer
        self.stillImage = nil
        self.imageKey = nil
        self.transform = transform
        self.preferredTransform = preferredTransform
        self.opacity = opacity
        self.blendMode = blendMode
        self.color = color
        self.lut = lut
        self.lutStrength = lutStrength
        self.chromaKey = chromaKey
        self.secondary = secondary
        self.mask = mask
    }

    init(
        stillImage: CGImage,
        imageKey: String?,
        transform: ClipTransform,
        preferredTransform: CGAffineTransform,
        opacity: Float,
        blendMode: ClipBlendMode,
        color: ClipColorGrade = .identity,
        lut: LUTTable? = nil,
        lutStrength: Float = 1,
        chromaKey: ClipChromaKey? = nil,
        secondary: ClipSecondaryGrade? = nil,
        mask: MaskCoverage? = nil
    ) {
        self.pixelBuffer = nil
        self.stillImage = stillImage
        self.imageKey = imageKey
        self.transform = transform
        self.preferredTransform = preferredTransform
        self.opacity = opacity
        self.blendMode = blendMode
        self.color = color
        self.lut = lut
        self.lutStrength = lutStrength
        self.chromaKey = chromaKey
        self.secondary = secondary
        self.mask = mask
    }
}

struct MetalTransitionFrame {
    let fromBuffer: CVPixelBuffer?
    let fromStillImage: CGImage?
    let fromImageKey: String?
    let toBuffer: CVPixelBuffer?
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
    let fromMask: MaskCoverage?
    let toMask: MaskCoverage?
    let kind: TransitionKind
    let progress: Float

    init(
        fromBuffer: CVPixelBuffer,
        toBuffer: CVPixelBuffer,
        fromPreferredTransform: CGAffineTransform,
        toPreferredTransform: CGAffineTransform,
        fromColor: ClipColorGrade = .identity,
        toColor: ClipColorGrade = .identity,
        fromLUT: LUTTable? = nil,
        toLUT: LUTTable? = nil,
        fromLUTStrength: Float = 1,
        toLUTStrength: Float = 1,
        fromChromaKey: ClipChromaKey? = nil,
        toChromaKey: ClipChromaKey? = nil,
        fromSecondary: ClipSecondaryGrade? = nil,
        toSecondary: ClipSecondaryGrade? = nil,
        fromMask: MaskCoverage? = nil,
        toMask: MaskCoverage? = nil,
        kind: TransitionKind,
        progress: Float
    ) {
        self.fromBuffer = fromBuffer
        self.fromStillImage = nil
        self.fromImageKey = nil
        self.toBuffer = toBuffer
        self.toStillImage = nil
        self.toImageKey = nil
        self.fromPreferredTransform = fromPreferredTransform
        self.toPreferredTransform = toPreferredTransform
        self.fromColor = fromColor
        self.toColor = toColor
        self.fromLUT = fromLUT
        self.toLUT = toLUT
        self.fromLUTStrength = fromLUTStrength
        self.toLUTStrength = toLUTStrength
        self.fromChromaKey = fromChromaKey
        self.toChromaKey = toChromaKey
        self.fromSecondary = fromSecondary
        self.toSecondary = toSecondary
        self.fromMask = fromMask
        self.toMask = toMask
        self.kind = kind
        self.progress = progress
    }

    init(
        fromBuffer: CVPixelBuffer?,
        fromStillImage: CGImage?,
        fromImageKey: String?,
        toBuffer: CVPixelBuffer?,
        toStillImage: CGImage?,
        toImageKey: String?,
        fromPreferredTransform: CGAffineTransform,
        toPreferredTransform: CGAffineTransform,
        fromColor: ClipColorGrade = .identity,
        toColor: ClipColorGrade = .identity,
        fromLUT: LUTTable? = nil,
        toLUT: LUTTable? = nil,
        fromLUTStrength: Float = 1,
        toLUTStrength: Float = 1,
        fromChromaKey: ClipChromaKey? = nil,
        toChromaKey: ClipChromaKey? = nil,
        fromSecondary: ClipSecondaryGrade? = nil,
        toSecondary: ClipSecondaryGrade? = nil,
        fromMask: MaskCoverage? = nil,
        toMask: MaskCoverage? = nil,
        kind: TransitionKind,
        progress: Float
    ) {
        self.fromBuffer = fromBuffer
        self.fromStillImage = fromStillImage
        self.fromImageKey = fromImageKey
        self.toBuffer = toBuffer
        self.toStillImage = toStillImage
        self.toImageKey = toImageKey
        self.fromPreferredTransform = fromPreferredTransform
        self.toPreferredTransform = toPreferredTransform
        self.fromColor = fromColor
        self.toColor = toColor
        self.fromLUT = fromLUT
        self.toLUT = toLUT
        self.fromLUTStrength = fromLUTStrength
        self.toLUTStrength = toLUTStrength
        self.fromChromaKey = fromChromaKey
        self.toChromaKey = toChromaKey
        self.fromSecondary = fromSecondary
        self.toSecondary = toSecondary
        self.fromMask = fromMask
        self.toMask = toMask
        self.kind = kind
        self.progress = progress
    }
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
    let device: MTLDevice
    let queue: MTLCommandQueue
    let sampler: MTLSamplerState
    let pipelines: [ClipBlendMode: MTLRenderPipelineState]
    let transitionPipeline: MTLRenderPipelineState
    let textureCache: CVMetalTextureCache
    var lutTextures: [UUID: MTLTexture] = [:]
    var maskTextures: [UUID: MTLTexture] = [:]
    var stillTextures: [String: MTLTexture] = [:]
    var curveTextures: [ClipColorCurves: MTLTexture] = [:]

    init() throws {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue()
        else {
            throw MetalRenderError.deviceUnavailable
        }
        let functions = try MetalShaderLibrary.makeFunctions(device: device)
        self.device = device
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

extension MetalFrameRenderer {
    func curveTexture(for curves: ClipColorCurves) -> MTLTexture? {
        if let cached = curveTextures[curves] {
            return cached
        }
        let size = 256
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba32Float,
            width: size,
            height: 1,
            mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = [.shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            return nil
        }
        var samples = [Float](repeating: 1, count: size * 4)
        for index in 0..<size {
            let input = Double(index) / Double(size - 1)
            let offset = index * 4
            samples[offset] = Float(curves.mapped(input, channel: 0))
            samples[offset + 1] = Float(curves.mapped(input, channel: 1))
            samples[offset + 2] = Float(curves.mapped(input, channel: 2))
            samples[offset + 3] = 1
        }
        samples.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, size, 1),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: size * 4 * MemoryLayout<Float>.size
            )
        }
        if curveTextures.count > 32 {
            curveTextures.removeAll()
        }
        curveTextures[curves] = texture
        return texture
    }
}

// swiftlint:enable file_length
