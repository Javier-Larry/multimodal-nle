import AVFoundation
import CoreVideo
import Foundation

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

    private static func makeSilentVideo(
        at url: URL,
        duration: Double,
        size: CGSize,
        fps: Int32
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

        let frameCount = max(1, Int((duration * Double(fps)).rounded()))
        for frame in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            let buffer = try makePixelBuffer(size: size, frame: frame)
            let time = CMTime(value: Int64(frame), timescale: fps)
            guard adaptor.append(buffer, withPresentationTime: time) else {
                throw writer.error ?? MediaFactoryError.appendFailed
            }
        }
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

    private static func makePixelBuffer(
        size: CGSize,
        frame: Int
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
                pointer[offset] = UInt8((column + frame * 8) % 255)
                pointer[offset + 1] = 80
                pointer[offset + 2] = 160
                pointer[offset + 3] = 255
            }
        }
        return buffer
    }

    private static func makeToneAudio(at url: URL, duration: Double) throws {
        try? FileManager.default.removeItem(at: url)
        let sampleRate = 44_100.0
        guard
            let format = AVAudioFormat(
                standardFormatWithSampleRate: sampleRate,
                channels: 1
            )
        else {
            throw MediaFactoryError.audioFormat
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frameCount = AVAudioFrameCount(duration * sampleRate)
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: frameCount
            ),
            let channel = buffer.floatChannelData?[0]
        else {
            throw MediaFactoryError.audioFormat
        }
        buffer.frameLength = frameCount
        for index in 0..<Int(frameCount) {
            let phase = 2 * Double.pi * 440 * Double(index) / sampleRate
            channel[index] = Float(0.2 * sin(phase))
        }
        try file.write(from: buffer)
    }

    private static func combine(
        video: URL,
        audio: URL,
        into outputURL: URL
    ) async throws {
        try? FileManager.default.removeItem(at: outputURL)
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        let videoSource = try await videoAsset.loadTracks(withMediaType: .video).first
        let audioSource = try await audioAsset.loadTracks(withMediaType: .audio).first
        guard let videoSource, let audioSource else {
            throw MediaFactoryError.missingTrack
        }

        let videoDuration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        guard
            let videoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ),
            let audioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw MediaFactoryError.compositionTrack
        }
        try videoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: videoDuration),
            of: videoSource,
            at: .zero
        )
        try audioTrack.insertTimeRange(
            CMTimeRange(
                start: .zero,
                duration: CMTimeMinimum(videoDuration, audioDuration)
            ),
            of: audioSource,
            at: .zero
        )
        try await export(composition, to: outputURL)
    }

    private static func export(
        _ composition: AVMutableComposition,
        to outputURL: URL
    ) async throws {
        guard
            let session = AVAssetExportSession(
                asset: composition,
                presetName: AVAssetExportPresetHighestQuality
            )
        else {
            throw MediaFactoryError.exportSession
        }
        session.outputURL = outputURL
        session.outputFileType = .mov
        await withCheckedContinuation { continuation in
            session.exportAsynchronously {
                continuation.resume()
            }
        }
        guard session.status == .completed else {
            throw session.error ?? MediaFactoryError.exportFailed
        }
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
