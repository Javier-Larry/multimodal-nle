import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import TimelineCore

public enum ReverseMovieError: Error {
    case noVideoTrack
    case cannotStartWriting
    case cannotAppendFrame
    case writeFailed
}

/// Re-encodes a source window backwards at a fixed frame rate. AVFoundation
/// cannot play a track in reverse, so this materializes a normal forward movie
/// whose frames are reversed. Audio is intentionally omitted.
public enum ReverseMovieWriter {
    private struct MovieOutput {
        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let adaptor: AVAssetWriterInputPixelBufferAdaptor
    }

    private struct FrameContext {
        let generator: AVAssetImageGenerator
        let output: MovieOutput
        let frameCount: Int
        let fps: Double
        let sourceStart: Double
        let sourceDuration: Double
        let size: CGSize
    }

    public static func writeReversed(
        source: URL,
        sourceRange: TimeRange,
        frameRate: RationalTime,
        output: URL,
        size: CGSize = CGSize(width: 1920, height: 1080)
    ) async throws {
        let asset = AVURLAsset(url: source)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !tracks.isEmpty else {
            throw ReverseMovieError.noVideoTrack
        }
        let fps = max(
            1.0,
            Double(frameRate.num) / Double(max(1, frameRate.den))
        )
        let sourceStart = seconds(sourceRange.start)
        let sourceDuration = seconds(sourceRange.duration)
        let frameCount = max(1, Int(ceil(sourceDuration * fps)))
        if FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.removeItem(at: output)
        }
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let movie = try makeOutput(at: output, size: size, fps: fps)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = size
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        try await appendFrames(
            FrameContext(
                generator: generator,
                output: movie,
                frameCount: frameCount,
                fps: fps,
                sourceStart: sourceStart,
                sourceDuration: sourceDuration,
                size: size
            )
        )
        movie.input.markAsFinished()
        await movie.writer.finishWriting()
        guard movie.writer.status == .completed else {
            throw ReverseMovieError.writeFailed
        }
    }

    private static func makeOutput(
        at url: URL,
        size: CGSize,
        fps: Double
    ) throws -> MovieOutput {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 8_000_000,
                    AVVideoExpectedSourceFrameRateKey: Int(fps)
                ]
            ]
        )
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height)
            ]
        )
        guard writer.canAdd(input) else {
            throw ReverseMovieError.cannotStartWriting
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw ReverseMovieError.cannotStartWriting
        }
        writer.startSession(atSourceTime: .zero)
        return MovieOutput(writer: writer, input: input, adaptor: adaptor)
    }

    private static func appendFrames(_ context: FrameContext) async throws {
        for index in 0..<context.frameCount {
            let offset = context.sourceDuration
                - (Double(index) + 0.5) / context.fps
            let time = CMTime(
                seconds: context.sourceStart
                    + max(0, min(offset, context.sourceDuration - 0.001)),
                preferredTimescale: 600
            )
            let image = try await context.generator.image(at: time).image
            let buffer = try makeBuffer(
                image: image,
                size: context.size,
                pool: context.output.adaptor.pixelBufferPool
            )
            while !context.output.input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(4))
            }
            let presentation = CMTime(
                value: CMTimeValue(index),
                timescale: CMTimeScale(context.fps.rounded())
            )
            guard context.output.adaptor.append(
                buffer,
                withPresentationTime: presentation
            ) else {
                throw ReverseMovieError.cannotAppendFrame
            }
        }
    }

    private static func makeBuffer(
        image: CGImage,
        size: CGSize,
        pool: CVPixelBufferPool?
    ) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            CVPixelBufferCreate(
                nil,
                Int(size.width),
                Int(size.height),
                kCVPixelFormatType_32BGRA,
                nil,
                &buffer
            )
        }
        guard let pixelBuffer = buffer else {
            throw ReverseMovieError.writeFailed
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer),
              let context = CGContext(
                  data: base,
                  width: Int(size.width),
                  height: Int(size.height),
                  bitsPerComponent: 8,
                  bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                      | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            throw ReverseMovieError.writeFailed
        }
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let scale = min(
            size.width / CGFloat(image.width),
            size.height / CGFloat(image.height)
        )
        let width = CGFloat(image.width) * scale
        let height = CGFloat(image.height) * scale
        context.draw(
            image,
            in: CGRect(
                x: (size.width - width) / 2,
                y: (size.height - height) / 2,
                width: width,
                height: height
            )
        )
        return pixelBuffer
    }

    private static func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }
}
