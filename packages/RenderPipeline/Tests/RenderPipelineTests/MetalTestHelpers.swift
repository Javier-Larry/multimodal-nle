import CoreVideo
import Foundation
import Testing

struct BGRA {
    let blue: UInt8
    let green: UInt8
    let red: UInt8
    let alpha: UInt8
}

func makePixelBuffer(
    width: Int,
    height: Int,
    color: BGRA
) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let attributes: [String: Any] = [
        kCVPixelBufferMetalCompatibilityKey as String: true,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
    ]
    let status = CVPixelBufferCreate(
        kCFAllocatorDefault,
        width,
        height,
        kCVPixelFormatType_32BGRA,
        attributes as CFDictionary,
        &buffer
    )
    guard status == kCVReturnSuccess, let buffer else {
        throw MetalTestError.pixelBuffer
    }

    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else {
        throw MetalTestError.pixelBuffer
    }
    let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
    for row in 0..<height {
        let pointer = base.advanced(by: row * bytesPerRow)
            .assumingMemoryBound(to: UInt8.self)
        for column in 0..<width {
            let offset = column * 4
            pointer[offset] = color.blue
            pointer[offset + 1] = color.green
            pointer[offset + 2] = color.red
            pointer[offset + 3] = color.alpha
        }
    }
    return buffer
}

func pixel(
    in buffer: CVPixelBuffer,
    column: Int,
    row: Int
) throws -> BGRA {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else {
        throw MetalTestError.pixelBuffer
    }
    let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
    let pointer = base.advanced(by: row * bytesPerRow + column * 4)
        .assumingMemoryBound(to: UInt8.self)
    return BGRA(
        blue: pointer[0],
        green: pointer[1],
        red: pointer[2],
        alpha: pointer[3]
    )
}

func expectColor(
    _ color: BGRA,
    red: UInt8,
    green: UInt8,
    blue: UInt8,
    tolerance: Int = 4,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(
        abs(Int(color.red) - Int(red)) <= tolerance,
        "red \(color.red) != \(red)",
        sourceLocation: sourceLocation
    )
    #expect(
        abs(Int(color.green) - Int(green)) <= tolerance,
        "green \(color.green) != \(green)",
        sourceLocation: sourceLocation
    )
    #expect(
        abs(Int(color.blue) - Int(blue)) <= tolerance,
        "blue \(color.blue) != \(blue)",
        sourceLocation: sourceLocation
    )
}

enum MetalTestError: Error {
    case pixelBuffer
}
