import AVFoundation
import CoreVideo
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@Suite("Reverse movie")
struct ReverseMovieTests {
    @Test("a short movie is re-encoded backwards")
    func reverse() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("reverse-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.mp4")
        try await makeMovie(at: source)
        let duration = try await AVURLAsset(url: source).load(.duration)
        let seconds = CMTimeGetSeconds(duration)
        #expect(seconds > 0.5)
        let range = try TimeRange(
            start: .zero,
            end: try RationalTime(
                num: Int64((seconds * 600).rounded()),
                den: 600
            )
        )
        let output = directory.appendingPathComponent("reversed.mp4")
        try await ReverseMovieWriter.writeReversed(
            source: source,
            sourceRange: range,
            frameRate: try RationalTime(num: 10, den: 1),
            output: output,
            size: CGSize(width: 64, height: 64)
        )
        #expect(FileManager.default.fileExists(atPath: output.path))
        let reversedDuration = try await AVURLAsset(url: output)
            .load(.duration)
        #expect(CMTimeGetSeconds(reversedDuration) > 0.5)
    }

    private func makeMovie(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: 64,
                AVVideoHeightKey: 64
            ]
        )
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 64,
                kCVPixelBufferHeightKey as String: 64
            ]
        )
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for index in 0..<8 {
            try await appendFrame(
                index: index,
                input: input,
                adaptor: adaptor
            )
        }
        input.markAsFinished()
        await writer.finishWriting()
    }

    private func appendFrame(
        index: Int,
        input: AVAssetWriterInput,
        adaptor: AVAssetWriterInputPixelBufferAdaptor
    ) async throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(
            nil,
            64,
            64,
            kCVPixelFormatType_32BGRA,
            nil,
            &buffer
        )
        let pixelBuffer = try #require(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
            let bytes = base.assumingMemoryBound(to: UInt8.self)
            for offset in stride(from: 0, to: 64 * 64 * 4, by: 4) {
                bytes[offset] = 0
                bytes[offset + 1] = 0
                bytes[offset + 2] = 255
                bytes[offset + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        while !input.isReadyForMoreMediaData {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(adaptor.append(
            pixelBuffer,
            withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10)
        ))
    }
}
