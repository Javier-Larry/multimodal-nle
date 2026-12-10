import CoreVideo
import Foundation

/// One scope reading of a rendered frame.
///
/// The analyzer is headless on purpose: the UI pass will draw these bins, but
/// grading tools and the agent can already call it to answer "is this shot
/// clipping?" without copying a frame into a view.
public struct ScopeReport: Sendable, Equatable {
    /// Luma distribution per image column, `columns * levels` bins.
    public let waveform: [UInt32]
    /// Chroma distribution on the Cb/Cr plane, `chromaSize * chromaSize` bins.
    public let vectorscope: [UInt32]
    public let columns: Int
    public let levels: Int
    public let chromaSize: Int
    public let minimumLuma: Double
    public let maximumLuma: Double
    public let meanLuma: Double
    public let pixelCount: Int

    public func waveformBin(column: Int, level: Int) -> UInt32 {
        guard
            column >= 0, column < columns,
            level >= 0, level < levels
        else {
            return 0
        }
        return waveform[column * levels + level]
    }

    public func vectorscopeBin(column: Int, row: Int) -> UInt32 {
        guard
            column >= 0, column < chromaSize,
            row >= 0, row < chromaSize
        else {
            return 0
        }
        return vectorscope[row * chromaSize + column]
    }

    /// Fraction of pixels at or above `level`, useful for clipping checks.
    public func fraction(atOrAbove level: Int) -> Double {
        guard pixelCount > 0, level >= 0, level < levels else {
            return 0
        }
        var count = 0
        for levelIndex in level..<levels {
            for column in 0..<columns {
                count += Int(waveformBin(column: column, level: levelIndex))
            }
        }
        return Double(count) / Double(pixelCount)
    }
}

public enum ScopeError: Error, Equatable {
    case unsupportedPixelFormat
    case unreadableFrame
    case invalidShape
}

/// CPU luma waveform and chroma vectorscope for a BGRA pixel buffer.
///
/// This intentionally reads one frame on the calling thread; it runs when the
/// user asks for scopes, not per rendered frame.
public enum ScopeAnalyzer {
    public static func analyze(
        pixelBuffer: CVPixelBuffer,
        columns: Int = 256,
        levels: Int = 128,
        chromaSize: Int = 64
    ) throws -> ScopeReport {
        guard
            CVPixelBufferGetPixelFormatType(pixelBuffer)
                == kCVPixelFormatType_32BGRA
        else {
            throw ScopeError.unsupportedPixelFormat
        }
        guard
            columns > 0, levels > 0, chromaSize > 0,
            columns <= 4096, levels <= 1024, chromaSize <= 512
        else {
            throw ScopeError.invalidShape
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0 else {
            throw ScopeError.unreadableFrame
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            throw ScopeError.unreadableFrame
        }

        let pixelCount = width * height
        let bins = scan(
            base: base,
            geometry: ScanGeometry(
                width: width,
                height: height,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                columns: columns,
                levels: levels,
                chromaSize: chromaSize
            )
        )
        return ScopeReport(
            waveform: bins.waveform,
            vectorscope: bins.vectorscope,
            columns: columns,
            levels: levels,
            chromaSize: chromaSize,
            minimumLuma: bins.minimumLuma,
            maximumLuma: bins.maximumLuma,
            meanLuma: bins.lumaSum / Double(pixelCount),
            pixelCount: pixelCount
        )
    }

    private struct Bins {
        var waveform: [UInt32]
        var vectorscope: [UInt32]
        var minimumLuma = 1.0
        var maximumLuma = 0.0
        var lumaSum = 0.0
    }

    private struct ScanGeometry {
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let columns: Int
        let levels: Int
        let chromaSize: Int
    }

    private static func scan(
        base: UnsafeMutableRawPointer,
        geometry: ScanGeometry
    ) -> Bins {
        var bins = Bins(
            waveform: [UInt32](
                repeating: 0,
                count: geometry.columns * geometry.levels
            ),
            vectorscope: [UInt32](
                repeating: 0,
                count: geometry.chromaSize * geometry.chromaSize
            )
        )
        for row in 0..<geometry.height {
            let pointer = base.advanced(by: row * geometry.bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for column in 0..<geometry.width {
                let sample = sample(
                    pointer: pointer,
                    column: column,
                    levels: geometry.levels,
                    chromaSize: geometry.chromaSize
                )
                let columnBin = min(
                    column * geometry.columns / geometry.width,
                    geometry.columns - 1
                )
                bins.waveform[
                    columnBin * geometry.levels
                        + bin(sample.luma, count: geometry.levels)
                ] += 1
                bins.vectorscope[
                    sample.chromaRow * geometry.chromaSize
                        + sample.chromaColumn
                ] += 1
                bins.minimumLuma = min(bins.minimumLuma, sample.luma)
                bins.maximumLuma = max(bins.maximumLuma, sample.luma)
                bins.lumaSum += sample.luma
            }
        }
        return bins
    }

    private struct Sample {
        let luma: Double
        let chromaColumn: Int
        let chromaRow: Int
    }

    private static func sample(
        pointer: UnsafePointer<UInt8>,
        column: Int,
        levels: Int,
        chromaSize: Int
    ) -> Sample {
        let offset = column * 4
        let blue = Double(pointer[offset]) / 255
        let green = Double(pointer[offset + 1]) / 255
        let red = Double(pointer[offset + 2]) / 255
        let luma = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return Sample(
            luma: luma,
            chromaColumn: bin((blue - luma) * 0.5 + 0.5, count: chromaSize),
            chromaRow: bin((red - luma) * 0.5 + 0.5, count: chromaSize)
        )
    }

    private static func bin(_ value: Double, count: Int) -> Int {
        let clamped = min(max(value, 0), 1)
        return min(Int((clamped * Double(count - 1)).rounded()), count - 1)
    }
}
