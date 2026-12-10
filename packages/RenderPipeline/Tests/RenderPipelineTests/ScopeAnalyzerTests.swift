import CoreVideo
import Foundation
import Testing
@testable import RenderPipeline

private func scopeBin(_ value: Double, count: Int) -> Int {
    let clamped = min(max(value, 0), 1)
    return min(Int((clamped * Double(count - 1)).rounded()), count - 1)
}

private func makeArgumentBuffer(
    width: Int,
    height: Int,
    pixelFormat: OSType
) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
        kCFAllocatorDefault,
        width,
        height,
        pixelFormat,
        nil,
        &buffer
    )
    guard status == kCVReturnSuccess, let buffer else {
        throw MetalTestError.pixelBuffer
    }
    return buffer
}

@Suite("Scope analyzer")
struct ScopeAnalyzerTests {
    @Test("a black frame sits at the bottom of the waveform")
    func blackFrame() throws {
        let buffer = try makePixelBuffer(
            width: 8,
            height: 4,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        let report = try ScopeAnalyzer.analyze(
            pixelBuffer: buffer,
            columns: 4,
            levels: 16,
            chromaSize: 8
        )

        #expect(report.pixelCount == 32)
        #expect(report.minimumLuma == 0)
        #expect(report.maximumLuma == 0)
        #expect(report.waveformBin(column: 0, level: 0) == 8)
        #expect(report.waveform.reduce(0, +) == 32)
        #expect(report.fraction(atOrAbove: 0) == 1)
        #expect(report.fraction(atOrAbove: 1) == 0)
    }

    @Test("white pixels land in the top wave and the neutral center")
    func whiteFrame() throws {
        let buffer = try makePixelBuffer(
            width: 8,
            height: 4,
            color: BGRA(blue: 255, green: 255, red: 255, alpha: 255)
        )
        let report = try ScopeAnalyzer.analyze(
            pixelBuffer: buffer,
            columns: 4,
            levels: 16,
            chromaSize: 8
        )

        let top = report.levels - 1
        #expect(report.waveformBin(column: 0, level: top) == 8)
        #expect(report.maximumLuma == 1)
        let neutral = scopeBin(0.5, count: 8)
        #expect(report.vectorscopeBin(column: neutral, row: neutral) == 32)
    }

    @Test("red frames follow the BT.709 luma and chroma positions")
    func redFrame() throws {
        let buffer = try makePixelBuffer(
            width: 4,
            height: 4,
            color: BGRA(blue: 0, green: 0, red: 255, alpha: 255)
        )
        let report = try ScopeAnalyzer.analyze(
            pixelBuffer: buffer,
            columns: 2,
            levels: 64,
            chromaSize: 16
        )

        let luma = 0.2126
        #expect(report.meanLuma > luma - 0.01)
        #expect(report.meanLuma < luma + 0.01)
        let level = scopeBin(luma, count: 64)
        #expect(report.waveformBin(column: 0, level: level) == 8)

        let chromaColumn = scopeBin((0 - luma) * 0.5 + 0.5, count: 16)
        let chromaRow = scopeBin((1 - luma) * 0.5 + 0.5, count: 16)
        #expect(
            report.vectorscopeBin(column: chromaColumn, row: chromaRow) == 16
        )
    }

    @Test("waveform columns cover the image width evenly")
    func columnMapping() throws {
        let buffer = try makePixelBuffer(
            width: 8,
            height: 2,
            color: BGRA(blue: 0, green: 255, red: 0, alpha: 255)
        )
        let report = try ScopeAnalyzer.analyze(
            pixelBuffer: buffer,
            columns: 4,
            levels: 8,
            chromaSize: 4
        )
        let level = scopeBin(0.7152, count: 8)
        for column in 0..<4 {
            #expect(report.waveformBin(column: column, level: level) == 4)
        }
        #expect(report.waveform.reduce(0, +) == 16)
        #expect(report.vectorscope.reduce(0, +) == 16)
    }

    @Test("explicit pixel formats and shapes are rejected")
    func rejectsBadInput() throws {
        let bgra = try makePixelBuffer(
            width: 2,
            height: 2,
            color: BGRA(blue: 0, green: 0, red: 0, alpha: 255)
        )
        #expect(throws: ScopeError.invalidShape) {
            _ = try ScopeAnalyzer.analyze(pixelBuffer: bgra, columns: 0)
        }
        #expect(throws: ScopeError.invalidShape) {
            _ = try ScopeAnalyzer.analyze(pixelBuffer: bgra, levels: 2048)
        }

        let argb = try makeArgumentBuffer(
            width: 2,
            height: 2,
            pixelFormat: kCVPixelFormatType_32ARGB
        )
        #expect(throws: ScopeError.unsupportedPixelFormat) {
            _ = try ScopeAnalyzer.analyze(pixelBuffer: argb)
        }
    }
}
