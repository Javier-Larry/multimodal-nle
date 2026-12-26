// swiftlint:disable function_body_length
import AVFoundation
import CoreVideo
import Foundation
import Metal
import SceneKit
import TimelineCore

/// Composes one frame at a time from a built SceneKit scene into a BGRA pixel
/// buffer. `@MainActor` because SceneKit objects are not Sendable.
@MainActor
final class Text3DFrameComposer {
    private let spec: Text3DSpec
    private let built: Text3DScene
    private let device: any MTLDevice
    private let commandQueue: any MTLCommandQueue
    private let textureCache: CVMetalTextureCache
    private let sceneRenderer: SCNRenderer

    init(spec: Text3DSpec) throws {
        self.spec = spec
        self.built = try Text3DSceneBuilder.build(spec)
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue()
        else {
            throw Text3DError.rendererUnavailable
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
            throw Text3DError.rendererUnavailable
        }
        self.device = device
        self.commandQueue = queue
        self.textureCache = cache
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = built.scene
        renderer.pointOfView = built.cameraNode
        renderer.autoenablesDefaultLighting = false
        self.sceneRenderer = renderer
    }

    func draw(frame: Int, frameCount: Int, into pixelBuffer: CVPixelBuffer) throws {
        let progress = frameCount > 1
            ? Double(frame) / Double(frameCount - 1)
            : 0
        built.positionCamera(progress: progress)
        var cvTexture: CVMetalTexture?
        let textureStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            textureCache,
            pixelBuffer,
            nil,
            .bgra8Unorm,
            spec.width,
            spec.height,
            0,
            &cvTexture
        )
        guard textureStatus == kCVReturnSuccess,
              let cvTexture,
              let targetTexture = CVMetalTextureGetTexture(cvTexture),
              let commandBuffer = commandQueue.makeCommandBuffer()
        else {
            throw Text3DError.renderFailed
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targetTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = clearColor
        let viewport = CGRect(
            x: 0,
            y: 0,
            width: spec.width,
            height: spec.height
        )
        // Frames are posed directly on the camera; keeping SceneKit time at
        // zero avoids time-based actions and keeps random-access frame draws
        // identical regardless of the order frames are rendered in.
        sceneRenderer.render(
            atTime: 0,
            viewport: viewport,
            commandBuffer: commandBuffer,
            passDescriptor: pass
        )
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        CVMetalTextureCacheFlush(textureCache, 0)
        guard commandBuffer.status == .completed else {
            throw Text3DError.renderFailed
        }
    }

    private var clearColor: MTLClearColor {
        if spec.transparentBackground {
            return MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        }
        let color = spec.backgroundColor
        return MTLClearColor(
            red: color.red,
            green: color.green,
            blue: color.blue,
            alpha: color.alpha
        )
    }
}

/// Renders a `Text3DSpec` into a real ProRes 4444 `.mov`. The alpha channel is
/// preserved for transparent backgrounds so the clip drops onto footage as an
/// ordinary overlay asset. Same spec and frame always render the same camera
/// pose and geometry (there is no randomness or physics).
@MainActor
public struct Text3DRenderer {
    public init() {}

    public func render(_ spec: Text3DSpec, to url: URL) async throws -> URL {
        try? FileManager.default.removeItem(at: url)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try await write(spec, to: url)
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private func write(_ spec: Text3DSpec, to url: URL) async throws {
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        } catch {
            throw Text3DError.cannotWrite
        }
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.proRes4444,
                AVVideoWidthKey: spec.width,
                AVVideoHeightKey: spec.height
            ]
        )
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: spec.width,
                kCVPixelBufferHeightKey as String: spec.height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as CFDictionary
            ]
        )
        guard writer.canAdd(input) else {
            throw Text3DError.writerFailed
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw Text3DError.writerFailed
        }
        writer.startSession(atSourceTime: .zero)
        let composer = try Text3DFrameComposer(spec: spec)
        let frames = spec.frameCount
        let fps = Double(spec.frameRate.num) / Double(spec.frameRate.den)
        let timescale: Int32 = 600
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(4))
            }
            let buffer = try makePixelBuffer(adaptor: adaptor, spec: spec)
            try composer.draw(frame: frame, frameCount: frames, into: buffer)
            let time = CMTime(
                value: Int64((Double(frame) / fps * Double(timescale)).rounded()),
                timescale: timescale
            )
            guard adaptor.append(buffer, withPresentationTime: time) else {
                throw Text3DError.writerFailed
            }
        }
        input.markAsFinished()
        let duration = Double(spec.duration.num) / Double(spec.duration.den)
        writer.endSession(
            atSourceTime: CMTime(seconds: duration, preferredTimescale: timescale)
        )
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else {
            throw Text3DError.writerFailed
        }
    }

    private func makePixelBuffer(
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        spec: Text3DSpec
    ) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool {
            let status = CVPixelBufferPoolCreatePixelBuffer(
                kCFAllocatorDefault,
                pool,
                &buffer
            )
            if status == kCVReturnSuccess, let buffer {
                return buffer
            }
        }
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferMetalCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            spec.width,
            spec.height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw Text3DError.writerFailed
        }
        return buffer
    }
}

// swiftlint:enable function_body_length
