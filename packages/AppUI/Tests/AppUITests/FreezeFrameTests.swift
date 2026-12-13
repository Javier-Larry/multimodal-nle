import CoreVideo
import Foundation
import ImageIO
import Testing
@testable import AppUI

@Suite("Freeze frame")
struct FreezeFrameTests {
    @Test("a rendered frame is written as a readable PNG")
    func writesPNG() throws {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil,
            8,
            8,
            kCVPixelFormatType_32BGRA,
            [
                kCVPixelBufferCGImageCompatibilityKey: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey: true
            ] as CFDictionary,
            &buffer
        )
        #expect(status == kCVReturnSuccess)
        let pixelBuffer = try #require(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        let base = try #require(CVPixelBufferGetBaseAddress(pixelBuffer))
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        for index in stride(from: 0, to: 8 * 8 * 4, by: 4) {
            bytes[index] = 0
            bytes[index + 1] = 0
            bytes[index + 2] = 255
            bytes[index + 3] = 255
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("freeze-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("frame.png")
        try FreezeFrameWriter.writePNG(pixelBuffer, to: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        let source = try #require(
            CGImageSourceCreateWithURL(url as CFURL, nil)
        )
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 8)
        #expect(image.height == 8)
    }
}
