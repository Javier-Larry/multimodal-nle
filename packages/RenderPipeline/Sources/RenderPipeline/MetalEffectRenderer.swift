import CoreVideo
import Foundation
import Metal
import QuartzCore

/// Matches `EffectParams` in `metalEffectShaderSource` (8 floats, 32 bytes).
private struct EffectParams {
    var value0: Float = 0
    var value1: Float = 0
    var value2: Float = 0
    var value3: Float = 0
    var value4: Float = 0
    var value5: Float = 0
    var value6: Float = 0
    var value7: Float = 0
}

/// Applies an ordered list of GPU effect kernels to a 32BGRA frame buffer.
///
/// The renderer allocates ping-pong buffers for the duration of one `apply`
/// call only. It is not tied to the timeline schema; callers can use it from
/// tools, exports or batch frame processors.
public final class MetalEffectRenderer: @unchecked Sendable { // swiftlint:disable:this type_body_length
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipelines: [String: MTLComputePipelineState]
    private let textureCache: CVMetalTextureCache

    public init() throws {
        guard
            let device = MTLCreateSystemDefaultDevice(),
            let queue = device.makeCommandQueue()
        else {
            throw FrameEffectError.deviceUnavailable
        }
        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: metalEffectShaderSource, options: nil)
        } catch {
            throw FrameEffectError.shaderCompilationFailed
        }
        let names = [
            "fx_copy", "fx_blur", "fx_sharpen", "fx_glow", "fx_vignette",
            "fx_grain", "fx_pixelate", "fx_halftone", "fx_edge", "fx_chromatic"
        ]
        var pipelines: [String: MTLComputePipelineState] = [:]
        for name in names {
            guard let function = library.makeFunction(name: name) else {
                throw FrameEffectError.shaderCompilationFailed
            }
            do {
                pipelines[name] = try device.makeComputePipelineState(function: function)
            } catch {
                throw FrameEffectError.pipelineCreationFailed(name)
            }
        }
        var cache: CVMetalTextureCache?
        let status = CVMetalTextureCacheCreate(
            kCFAllocatorDefault,
            nil,
            device,
            nil,
            &cache
        )
        guard status == kCVReturnSuccess, let cache else {
            throw FrameEffectError.textureCreationFailed
        }
        self.device = device
        self.queue = queue
        self.pipelines = pipelines
        self.textureCache = cache
    }

    /// Returns value0 new buffer containing `source` with `effects` applied in order.
    public func apply(
        _ effects: [FrameEffect],
        to source: CVPixelBuffer
    ) throws(FrameEffectError) -> CVPixelBuffer {
        try FrameEffectValidation.check(effects)
        guard CVPixelBufferGetPixelFormatType(source) == kCVPixelFormatType_32BGRA else {
            throw FrameEffectError.unsupportedPixelFormat
        }
        let width = CVPixelBufferGetWidth(source)
        let height = CVPixelBufferGetHeight(source)
        guard width > 0, height > 0 else {
            throw FrameEffectError.bufferCreationFailed
        }
        do {
            var current = source
            if effects.isEmpty {
                let copy = try makeBuffer(width: width, height: height)
                try encode(
                    "fx_copy",
                    input: source,
                    extra: nil,
                    output: copy,
                    params: EffectParams()
                )
                return copy
            }
            for effect in effects {
                current = try apply(effect, input: current, width: width, height: height)
            }
            return current
        } catch let error as FrameEffectError {
            throw error
        } catch {
            throw FrameEffectError.commandFailed
        }
    }

    // swiftlint:disable:next function_body_length
    private func apply(
        _ effect: FrameEffect,
        input: CVPixelBuffer,
        width: Int,
        height: Int
    ) throws -> CVPixelBuffer {
        switch effect {
        case let .blur(radius):
            return try blur(input: input, radius: Float(radius), width: width, height: height)
        case let .sharpen(amount):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_sharpen", input: input, output: output,
                params: EffectParams(value0: Float(amount))
            )
            return output
        case let .glow(radius, intensity):
            let blurred = try blur(
                input: input, radius: Float(radius), width: width, height: height
            )
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_glow", input: input, extra: blurred, output: output,
                params: EffectParams(value0: Float(intensity))
            )
            return output
        case let .vignette(strength):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_vignette", input: input, output: output,
                params: EffectParams(value0: Float(strength))
            )
            return output
        case let .grain(intensity, seed):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_grain", input: input, output: output,
                params: EffectParams(value0: Float(intensity), value1: Float(seed))
            )
            return output
        case let .pixelate(blockSize):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_pixelate", input: input, output: output,
                params: EffectParams(value0: Float(blockSize))
            )
            return output
        case let .halftone(cellSize, angle):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_halftone", input: input, output: output,
                params: EffectParams(value0: Float(cellSize), value1: Float(angle))
            )
            return output
        case let .edgeDetect(strength):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_edge", input: input, output: output,
                params: EffectParams(value0: Float(strength))
            )
            return output
        case let .chromaticAberration(offset):
            let output = try makeBuffer(width: width, height: height)
            try encode(
                "fx_chromatic", input: input, output: output,
                params: EffectParams(value0: Float(offset))
            )
            return output
        }
    }

    /// Horizontal then vertical separable Gaussian.
    private func blur(
        input: CVPixelBuffer,
        radius: Float,
        width: Int,
        height: Int
    ) throws -> CVPixelBuffer {
        let horizontal = try makeBuffer(width: width, height: height)
        let sigma = max(radius * 0.45, 0.35)
        try encode(
            "fx_blur", input: input, output: horizontal,
            params: EffectParams(value0: radius, value1: sigma, value2: 1, value3: 0)
        )
        let vertical = try makeBuffer(width: width, height: height)
        try encode(
            "fx_blur", input: horizontal, output: vertical,
            params: EffectParams(value0: radius, value1: sigma, value2: 0, value3: 1)
        )
        return vertical
    }

    private func makeBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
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
            throw FrameEffectError.bufferCreationFailed
        }
        return buffer
    }

    private func texture(
        for buffer: CVPixelBuffer,
        usage: MTLTextureUsage
    ) throws -> MTLTexture {
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        var reference: CVMetalTexture?
        let attributes: CFDictionary = [
            kCVMetalTextureUsage as String: usage.rawValue
        ] as CFDictionary
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            buffer,
            attributes,
            .bgra8Unorm,
            width,
            height,
            0,
            &reference
        )
        guard status == kCVReturnSuccess, let reference else {
            throw FrameEffectError.textureCreationFailed
        }
        guard let texture = CVMetalTextureGetTexture(reference) else {
            throw FrameEffectError.textureCreationFailed
        }
        return texture
    }

    private func encode(
        _ name: String,
        input: CVPixelBuffer,
        extra: CVPixelBuffer? = nil,
        output: CVPixelBuffer,
        params: EffectParams
    ) throws {
        guard let pipeline = pipelines[name] else {
            throw FrameEffectError.pipelineCreationFailed(name)
        }
        let inputTexture = try texture(for: input, usage: .shaderRead)
        let outputTexture = try texture(for: output, usage: .shaderWrite)
        guard let commandBuffer = queue.makeCommandBuffer() else {
            throw FrameEffectError.commandFailed
        }
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else {
            throw FrameEffectError.commandFailed
        }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(inputTexture, index: 0)
        encoder.setTexture(outputTexture, index: 1)
        if let extra {
            let extraTexture = try texture(for: extra, usage: .shaderRead)
            encoder.setTexture(extraTexture, index: 2)
        }
        var parameters = params
        encoder.setBytes(
            &parameters,
            length: MemoryLayout<EffectParams>.stride,
            index: 0
        )
        let width = outputTexture.width
        let height = outputTexture.height
        let threadWidth = 16
        let threadHeight = 16
        let threads = MTLSize(
            width: (width + threadWidth - 1) / threadWidth,
            height: (height + threadHeight - 1) / threadHeight,
            depth: 1
        )
        encoder.dispatchThreadgroups(
            threads,
            threadsPerThreadgroup: MTLSize(width: threadWidth, height: threadHeight, depth: 1)
        )
        encoder.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        CVMetalTextureCacheFlush(textureCache, 0)
        guard commandBuffer.status == .completed else {
            throw FrameEffectError.commandFailed
        }
    }
}
