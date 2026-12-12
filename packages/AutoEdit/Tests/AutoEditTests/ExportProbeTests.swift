import CoreVideo
import Foundation
import Testing
@testable import AutoEdit

@Suite("Export probe")
struct ExportProbeTests {
    @Test("mean luma measures black, gray, and white frames")
    func meanLuma() throws {
        let black = try makeBuffer(fill: 0)
        let gray = try makeBuffer(fill: 128)
        let white = try makeBuffer(fill: 255)

        #expect(abs(ExportProbe.meanLuma(of: black) - 0) < 0.001)
        #expect(abs(ExportProbe.meanLuma(of: gray) - 128.0 / 255) < 0.01)
        #expect(abs(ExportProbe.meanLuma(of: white) - 1) < 0.001)
    }

    @Test("a probe with issues does not pass")
    func failedProbe() {
        let result = ExportProbeResult(
            duration: nil,
            width: 1920,
            height: 1080,
            sampleLuma: [],
            issues: ["sampled frames are black"]
        )
        #expect(!result.passed)
        let clean = ExportProbeResult(
            duration: nil,
            width: 1920,
            height: 1080,
            sampleLuma: [0.5],
            issues: []
        )
        #expect(clean.passed)
    }

    private func makeBuffer(fill: UInt8) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            nil,
            8,
            8,
            kCVPixelFormatType_32BGRA,
            nil,
            &buffer
        )
        #expect(status == kCVReturnSuccess)
        let pixelBuffer = try #require(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return pixelBuffer
        }
        let bytes = CVPixelBufferGetBytesPerRow(pixelBuffer)
            * CVPixelBufferGetHeight(pixelBuffer)
        memset(base, Int32(fill), bytes)
        return pixelBuffer
    }
}
