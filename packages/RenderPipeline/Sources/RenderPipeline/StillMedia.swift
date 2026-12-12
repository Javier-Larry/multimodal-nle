import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import TimelineCore

/// Loads still images once per build and keeps alpha intact.
enum StillImageLoader {
    static func load(url: URL, assetID: AssetID) throws -> CGImage {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw RenderPipelineError.imageInvalid(assetID)
        }
        let pixels = image.width * image.height
        guard pixels > 0, pixels <= 40_000_000 else {
            throw RenderPipelineError.imageInvalid(assetID)
        }
        return image
    }
}

/// A one-second black H.264 asset used as the base video track. AVFoundation
/// needs at least one video track with frames for preview/export, even when the
/// visible content comes from still or text layers.
enum BlackVideoFactory {
    static func videoURL() async throws -> URL {
        try await BlackVideoCache.shared.videoURL()
    }

    static func writeBlackVideo(to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let width = 320
        let height = 180
        let fps: Int32 = 30
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height
            ]
        )
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )
        guard writer.canAdd(input) else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? RenderPipelineError.compositionTrackUnavailable
        }
        writer.startSession(atSourceTime: .zero)

        try await writeFrames(input: input, adaptor: adaptor, writer: writer, fps: fps)
        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else {
            throw writer.error ?? RenderPipelineError.compositionTrackUnavailable
        }
    }

    private static func writeFrames(
        input: AVAssetWriterInput,
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        writer: AVAssetWriter,
        fps: Int32
    ) async throws {
        let width = 320
        let height = 180
        for frame in 0..<Int(fps) {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(2))
            }
            guard
                let pool = adaptor.pixelBufferPool,
                let buffer = try? makeBuffer(from: pool)
            else {
                throw RenderPipelineError.compositionTrackUnavailable
            }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer) {
                let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
                memset(base, 0, rowBytes * height)
                for row in 0..<height {
                    let pointer = base.advanced(by: row * rowBytes)
                        .assumingMemoryBound(to: UInt8.self)
                    for column in 0..<width {
                        pointer[column * 4 + 3] = 255
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(
                buffer,
                withPresentationTime: CMTime(value: Int64(frame), timescale: fps)
            ) else {
                throw writer.error ?? RenderPipelineError.compositionTrackUnavailable
            }
        }
    }

    private static func makeBuffer(from pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard status == kCVReturnSuccess, let buffer else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        return buffer
    }
}

/// Serializes writes to the shared one-second black asset. Tests and preview/
/// export builds can ask for it concurrently.
actor BlackVideoCache {
    static let shared = BlackVideoCache()

    private var cached: URL?

    func videoURL() async throws -> URL {
        if let cached, FileManager.default.fileExists(atPath: cached.path) {
            return cached
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MultimodalNLE", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let url = directory.appendingPathComponent("black-320x180-30.mov")
        if await isUsable(url) {
            cached = url
            return url
        }
        try await BlackVideoFactory.writeBlackVideo(to: url)
        cached = url
        return url
    }

    private func isUsable(_ url: URL) async -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return false
        }
        let asset = AVURLAsset(url: url)
        let tracks = try? await asset.loadTracks(withMediaType: .video)
        return tracks?.isEmpty == false
    }
}
