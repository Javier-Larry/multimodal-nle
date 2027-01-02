import CoreVideo
import Foundation
import Testing
@testable import RenderPipeline

// swiftlint:disable:next function_parameter_count
private func setPixel(
    _ buffer: CVPixelBuffer,
    pixelX: Int,
    pixelY: Int,
    red: UInt8,
    green: UInt8,
    blue: UInt8,
    alpha: UInt8 = 255
) {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
    let row = base.advanced(by: pixelY * CVPixelBufferGetBytesPerRow(buffer))
        .assumingMemoryBound(to: UInt8.self)
    row[pixelX * 4] = blue
    row[pixelX * 4 + 1] = green
    row[pixelX * 4 + 2] = red
    row[pixelX * 4 + 3] = alpha
}

private func solid(_ width: Int, _ height: Int, value: UInt8) throws -> CVPixelBuffer {
    try makePixelBuffer(
        width: width, height: height,
        color: BGRA(blue: value, green: value, red: value, alpha: 255)
    )
}

@Suite("Frame effect kernels")
struct EffectKernelTests {
    @Test("empty recipe returns an identical copy")
    func copy() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(8, 8, value: 90)
        let output = try renderer.apply([], to: source)
        #expect(output !== source)
        let result = try pixel(in: output, column: 3, row: 3)
        expectColor(result, red: 90, green: 90, blue: 90)
    }

    @Test("blur spreads a bright pixel to its neighbors")
    func blur() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(16, 16, value: 0)
        setPixel(source, pixelX: 8, pixelY: 8, red: 255, green: 255, blue: 255)
        let output = try renderer.apply([.blur(radius: 2)], to: source)
        let center = try pixel(in: output, column: 8, row: 8).red
        let neighbor = try pixel(in: output, column: 8, row: 7).red
        let corner = try pixel(in: output, column: 0, row: 0).red
        #expect(center > 20)
        #expect(center < 255)
        #expect(neighbor > 15)
        #expect(corner < 10)
    }

    @Test("sharpen increases contrast at a soft edge")
    func sharpen() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(16, 16, value: 100)
        for pixelY in 0..<16 {
            for pixelX in 8..<16 {
                setPixel(source, pixelX: pixelX, pixelY: pixelY, red: 200, green: 200, blue: 200)
            }
        }
        let output = try renderer.apply([.sharpen(amount: 2)], to: source)
        let darkSide = try pixel(in: output, column: 7, row: 8).red
        let brightSide = try pixel(in: output, column: 8, row: 8).red
        #expect(darkSide < 85)
        #expect(brightSide > 220)
    }

    @Test("glow blooms around a highlight")
    func glow() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(48, 48, value: 0)
        for pixelY in 22..<26 {
            for pixelX in 10..<14 {
                setPixel(source, pixelX: pixelX, pixelY: pixelY, red: 255, green: 255, blue: 255)
            }
        }
        let output = try renderer.apply(
            [.glow(radius: 8, intensity: 2)], to: source
        )
        let halo = try pixel(in: output, column: 19, row: 23).red
        let far = try pixel(in: output, column: 44, row: 44).red
        #expect(halo > 4)
        #expect(far < 3)
    }

    @Test("vignette darkens corners more than the center")
    func vignette() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(33, 33, value: 140)
        let output = try renderer.apply([.vignette(strength: 0.8)], to: source)
        let center = try pixel(in: output, column: 16, row: 16).red
        let corner = try pixel(in: output, column: 0, row: 0).red
        let edge = try pixel(in: output, column: 16, row: 0).red
        #expect(abs(Int(center) - 140) <= 2)
        #expect(corner < 40)
        #expect(edge < 120)
        #expect(corner < edge)
    }

    @Test("grain is deterministic per seed and neutral on average")
    func grain() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(32, 32, value: 128)
        let first = try renderer.apply([.grain(intensity: 0.5, seed: 7)], to: source)
        let second = try renderer.apply([.grain(intensity: 0.5, seed: 7)], to: source)
        let other = try renderer.apply([.grain(intensity: 0.5, seed: 8)], to: source)
        var differing = 0
        var total = 0
        for pixelY in 0..<32 {
            for pixelX in 0..<32 {
                let left = try pixel(in: first, column: pixelX, row: pixelY).red
                let right = try pixel(in: second, column: pixelX, row: pixelY).red
                let alternate = try pixel(in: other, column: pixelX, row: pixelY).red
                if left != alternate { differing += 1 }
                total += Int(left)
                #expect(left == right)
            }
        }
        #expect(differing > 900)
        let mean = Double(total) / (32 * 32)
        #expect(abs(mean - 128) < 3)
    }

    @Test("pixelate makes each block a flat color")
    func pixelate() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(16, 16, value: 0)
        for pixelY in 0..<16 {
            for pixelX in 0..<16 {
                let value = UInt8(pixelX * 16)
                setPixel(source, pixelX: pixelX, pixelY: pixelY, red: value, green: value, blue: value)
            }
        }
        let output = try renderer.apply([.pixelate(blockSize: 4)], to: source)
        let first = try pixel(in: output, column: 0, row: 0).red
        let last = try pixel(in: output, column: 3, row: 3).red
        let next = try pixel(in: output, column: 4, row: 0).red
        #expect(first == last)
        #expect(next > first)
        #expect(first == UInt8(2 * 16))
    }

    @Test("halftone produces bright dots and dark gaps")
    func halftone() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(32, 32, value: 128)
        let output = try renderer.apply(
            [.halftone(cellSize: 8, angle: 0.4)], to: source
        )
        var maximum = 0
        var minimum = 255
        for pixelY in 0..<32 {
            for pixelX in 0..<32 {
                let value = Int(try pixel(in: output, column: pixelX, row: pixelY).red)
                maximum = max(maximum, value)
                minimum = min(minimum, value)
            }
        }
        #expect(maximum > 100)
        #expect(minimum < 30)
    }

    @Test("edge detect lights up a luminance boundary only")
    func edges() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(16, 16, value: 0)
        for pixelY in 0..<16 {
            for pixelX in 8..<16 {
                setPixel(source, pixelX: pixelX, pixelY: pixelY, red: 255, green: 255, blue: 255)
            }
        }
        let output = try renderer.apply([.edgeDetect(strength: 1)], to: source)
        let boundaryDark = try pixel(in: output, column: 7, row: 8).red
        let boundaryBright = try pixel(in: output, column: 8, row: 8).red
        let interior = try pixel(in: output, column: 2, row: 8).red
        #expect(boundaryDark > 30)
        #expect(boundaryBright > 30)
        #expect(interior < 8)
    }

    @Test("chromatic aberration splits red and blue fringes")
    func chromatic() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(33, 33, value: 0)
        // Off-center stripe: red samples outward, blue inward, so the two
        // fringes land on opposite sides of the stripe.
        for pixelY in 0..<33 {
            for pixelX in 22..<24 {
                setPixel(source, pixelX: pixelX, pixelY: pixelY, red: 255, green: 255, blue: 255)
            }
        }
        let output = try renderer.apply([.chromaticAberration(offset: 4)], to: source)
        let inner = try pixel(in: output, column: 18, row: 16)
        let outer = try pixel(in: output, column: 27, row: 16)
        #expect(inner.red > 40)
        #expect(inner.blue < 15)
        #expect(outer.blue > 40)
        #expect(outer.red < 15)
    }

    @Test("effects chain in order and reject invalid parameters")
    func validation() throws {
        let renderer = try MetalEffectRenderer()
        let source = try solid(16, 16, value: 120)
        let output = try renderer.apply(
            [.blur(radius: 1), .vignette(strength: 0.4), .grain(intensity: 0.1, seed: 3)],
            to: source
        )
        let center = try pixel(in: output, column: 8, row: 8).red
        #expect(center > 80 && center < 160)
        #expect(throws: FrameEffectError.invalidParameter(.blur(radius: -1))) {
            _ = try renderer.apply([.blur(radius: -1)], to: source)
        }
        #expect(throws: FrameEffectError.invalidParameter(.pixelate(blockSize: 0))) {
            _ = try renderer.apply([.pixelate(blockSize: 0)], to: source)
        }
        #expect(throws: FrameEffectError.invalidParameter(.vignette(strength: 2))) {
            _ = try renderer.apply([.vignette(strength: 2)], to: source)
        }
    }
}
