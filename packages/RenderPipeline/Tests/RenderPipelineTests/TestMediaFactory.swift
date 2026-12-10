import AVFoundation
import CoreVideo
import Foundation

struct TestMediaColor {
    let red: UInt8
    let green: UInt8
    let blue: UInt8

    static let red = TestMediaColor(red: 255, green: 0, blue: 0)
    static let blue = TestMediaColor(red: 0, green: 0, blue: 255)
}

private struct VideoSpec {
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let writer: AVAssetWriter
    let duration: Double
    let size: CGSize
    let fps: Int32
    let color: TestMediaColor?
}

/// Generates tiny real media files so export tests exercise AVFoundation
/// instead of mocks. Everything is written under the caller's directory.
enum TestMediaFactory {
    static func makeVideoWithAudio(
        at outputURL: URL,
        duration: Double = 0.5,
        size: CGSize = CGSize(width: 160, height: 120),
        fps: Int32 = 10
    ) async throws {
        let directory = outputURL.deletingLastPathComponent()
        let silentVideo = directory.appendingPathComponent("silent.mov")
        let toneAudio = directory.appendingPathComponent("tone.wav")

        try await makeSilentVideo(
            at: silentVideo,
            duration: duration,
            size: size,
            fps: fps
        )
        try makeToneAudio(at: toneAudio, duration: duration)
        try await combine(
            video: silentVideo,
            audio: toneAudio,
            into: outputURL
        )
        try? FileManager.default.removeItem(at: silentVideo)
        try? FileManager.default.removeItem(at: toneAudio)
    }

    static func makeVideoWithoutAudio(
        at outputURL: URL,
        duration: Double = 0.5,
        size: CGSize = CGSize(width: 160, height: 120),
        fps: Int32 = 10
    ) async throws {
        try await makeSilentVideo(
            at: outputURL,
            duration: duration,
            size: size,
            fps: fps
        )
    }

    static func makeSolidVideo(
        at outputURL: URL,
        color: TestMediaColor,
        duration: Double = 0.5,
        size: CGSize = CGSize(width: 160, height: 120),
        fps: Int32 = 10
    ) async throws {
        try await makeSilentVideo(
            at: outputURL,
            duration: duration,
            size: size,
            fps: fps,
            color: color
        )
    }

    private static func makeSilentVideo(
        at url: URL,
        duration: Double,
        size: CGSize,
        fps: Int32,
        color: TestMediaColor? = nil
    ) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height)
            ]
        )
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height)
            ]
        )
        guard writer.canAdd(input) else {
            throw MediaFactoryError.writerSetup
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? MediaFactoryError.writerSetup
        }
        writer.startSession(atSourceTime: .zero)

        try await appendFrames(
            VideoSpec(
                input: input,
                adaptor: adaptor,
                writer: writer,
                duration: duration,
                size: size,
                fps: fps,
                color: color
            )
        )
        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }
        guard writer.status == .completed else {
            throw writer.error ?? MediaFactoryError.writerSetup
        }
    }

    private static func appendFrames(_ spec: VideoSpec) async throws {
        let frameCount = max(1, Int((spec.duration * Double(spec.fps)).rounded()))
        for frame in 0..<frameCount {
            while !spec.input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            let buffer = try makePixelBuffer(
                size: spec.size,
                frame: frame,
                color: spec.color
            )
            let time = CMTime(value: Int64(frame), timescale: spec.fps)
            guard spec.adaptor.append(buffer, withPresentationTime: time) else {
                throw spec.writer.error ?? MediaFactoryError.appendFailed
            }
        }
    }

    private static func makePixelBuffer(
        size: CGSize,
        frame: Int,
        color: TestMediaColor?
    ) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_32BGRA,
            nil,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw MediaFactoryError.pixelBuffer
        }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else {
            throw MediaFactoryError.pixelBuffer
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let height = Int(size.height)
        let width = Int(size.width)
        for row in 0..<height {
            let pointer = base.advanced(by: row * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for column in 0..<width {
                let offset = column * 4
                if let color {
                    pointer[offset] = color.blue
                    pointer[offset + 1] = color.green
                    pointer[offset + 2] = color.red
                } else {
                    pointer[offset] = UInt8((column + frame * 8) % 255)
                    pointer[offset + 1] = 80
                    pointer[offset + 2] = 160
                }
                pointer[offset + 3] = 255
            }
        }
        return buffer
    }
}

enum MediaFactoryError: Error {
    case writerSetup
    case appendFailed
    case pixelBuffer
    case audioFormat
    case missingTrack
    case compositionTrack
    case exportSession
    case exportFailed
}
