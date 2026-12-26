// swiftlint:disable function_body_length
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import SceneKit
import Testing
import TimelineCore
@testable import RenderPipeline

private func makeBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let attributes: [CFString: Any] = [
        kCVPixelBufferCGImageCompatibilityKey: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        kCVPixelBufferMetalCompatibilityKey: true,
        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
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
        throw CocoaError(.fileWriteUnknown)
    }
    return buffer
}

private func bytes(of buffer: CVPixelBuffer) -> [UInt8] {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
    var result = [UInt8](repeating: 0, count: width * height * 4)
    for row in 0..<height {
        let source = base.advanced(by: row * rowBytes)
            .assumingMemoryBound(to: UInt8.self)
        for column in 0..<(width * 4) {
            result[row * width * 4 + column] = source[column]
        }
    }
    return result
}

private struct AlphaStats {
    let transparent: Int
    let opaque: Int
    let partial: Int
}

private func alphaStats(_ pixelBytes: [UInt8]) -> AlphaStats {
    var transparent = 0
    var opaque = 0
    var partial = 0
    var index = 3
    while index < pixelBytes.count {
        let alpha = pixelBytes[index]
        if alpha == 0 {
            transparent += 1
        } else if alpha == 255 {
            opaque += 1
        } else {
            partial += 1
        }
        index += 4
    }
    return AlphaStats(transparent: transparent, opaque: opaque, partial: partial)
}

@Suite("Text 3D spec")
struct Text3DSpecTests {
    @Test("accepts valid text, hex colors and multiple lines")
    func validSpec() throws {
        let spec = try Text3DSpec(
            text: "  霓虹\nTEXT  ",
            material: .neon,
            cameraMove: .orbit,
            accent: try #require(Text3DColor(hex: "#00E5FF")),
            duration: try RationalTime(num: 2, den: 1),
            width: 1920,
            height: 1080,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(spec.text == "霓虹\nTEXT")
        #expect(spec.lineCount == 2)
        #expect(spec.frameCount == 60)
        #expect(spec.accent.hexString == "#00E5FFFF")
        #expect(Text3DColor(hex: "not-a-color") == nil)
    }

    @Test("rejects out-of-range and malformed specs")
    func invalidSpecs() throws {
        let second = try RationalTime(num: 1, den: 1)
        let checks: [() throws -> Text3DSpec] = [
            { try Text3DSpec(text: "   ", duration: second) },
            { try Text3DSpec(text: String(repeating: "a", count: 81), duration: second) },
            { try Text3DSpec(text: "一\n二\n三\n四\n五", duration: second) },
            { try Text3DSpec(text: String(repeating: "字", count: 33), duration: second) },
            { try Text3DSpec(text: "a", duration: .zero) },
            { try Text3DSpec(text: "a", duration: try RationalTime(num: 121, den: 1)) },
            { try Text3DSpec(text: "a", duration: second, width: 321) },
            { try Text3DSpec(text: "a", duration: second, height: 32) },
            { try Text3DSpec(text: "a", duration: second, extrusionDepth: 0) },
            { try Text3DSpec(text: "a", duration: second, chamferRadius: 0.5) },
            { try Text3DSpec(text: "a", duration: second, glowIntensity: 4) },
            {
                try Text3DSpec(
                    text: "a",
                    accent: Text3DColor(red: 2, green: 0, blue: 0),
                    duration: second
                )
            },
            {
                try Text3DSpec(
                    text: "a",
                    duration: second,
                    frameRate: try RationalTime(num: 240, den: 1)
                )
            },
            { try Text3DSpec(text: "a\tb", duration: second) },
            { try Text3DSpec(text: "a", fontName: "", duration: second) }
        ]
        for check in checks {
            #expect(throws: Text3DError.self) {
                _ = try check()
            }
        }
    }
}

@Suite("Text 3D scene and frames")
struct Text3DSceneTests {
    @MainActor
    @Test("builds SCNText lines with the requested extrusion, bevel and material")
    func buildsScene() throws {
        let spec = try Text3DSpec(
            text: "第一行\n第二行",
            material: .gold,
            cameraMove: .tilt,
            duration: try RationalTime(num: 1, den: 1),
            extrusionDepth: 0.3,
            chamferRadius: 0.04,
            width: 320,
            height: 180,
            frameRate: try RationalTime(num: 10, den: 1)
        )
        let built = try Text3DSceneBuilder.build(spec)
        #expect(built.geometryNodes.count == 2)
        #expect(built.textRoot.childNodes.count == 2)
        for node in built.geometryNodes {
            let text = try #require(node.geometry as? SCNText)
            #expect(abs(Double(text.extrusionDepth) - 0.3) < 0.0001)
            #expect(abs(Double(text.chamferRadius) - 0.04) < 0.0001)
            #expect(text.font != nil)
            let material = try #require(text.firstMaterial)
            #expect(material.lightingModel == .physicallyBased)
            #expect(material.metalness.contents != nil)
        }
        #expect(built.cameraNode.camera != nil)
        #expect(built.fitDistance > 1)
    }

    @MainActor
    @Test("frames are deterministic, animated and transparent by default")
    func rendersFrames() throws {
        let spec = try Text3DSpec(
            text: "3D 标题\nNEON",
            material: .neon,
            cameraMove: .orbit,
            duration: try RationalTime(num: 1, den: 1),
            width: 320,
            height: 180,
            frameRate: try RationalTime(num: 10, den: 1)
        )
        let builtA = try Text3DSceneBuilder.build(spec)
        let builtB = try Text3DSceneBuilder.build(spec)
        for progress in [0.0, 0.25, 0.75, 1.0] {
            builtA.positionCamera(progress: progress)
            builtB.positionCamera(progress: progress)
            #expect(builtA.cameraNode.simdWorldTransform == builtB.cameraNode.simdWorldTransform)
        }
        builtA.positionCamera(progress: 0)
        let pose0 = builtA.cameraNode.simdWorldTransform
        builtA.positionCamera(progress: 0.9)
        #expect(builtA.cameraNode.simdWorldTransform != pose0)

        let composer = try Text3DFrameComposer(spec: spec)
        let first = try makeBuffer(width: 320, height: 180)
        try composer.draw(frame: 0, frameCount: 10, into: first)
        let bytes0 = bytes(of: first)
        let stats = alphaStats(bytes0)
        #expect(stats.transparent > 10_000)
        #expect(stats.opaque > 100)

        let later = try makeBuffer(width: 320, height: 180)
        try composer.draw(frame: 9, frameCount: 10, into: later)
        let laterBytes = bytes(of: later)
        #expect(alphaStats(laterBytes).opaque > 100)
        #expect(laterBytes != bytes0)

        // Returning to the same frame reproduces the same pose; GPU edge
        // rasterization may differ by a couple of 8-bit levels.
        let repeated = try makeBuffer(width: 320, height: 180)
        try composer.draw(frame: 0, frameCount: 10, into: repeated)
        let repeatedBytes = bytes(of: repeated)
        let diffs = zip(bytes0, repeatedBytes).filter { $0 != $1 }
        #expect(diffs.count < 2_000)
        #expect(diffs.allSatisfy { abs(Int($0.0) - Int($0.1)) <= 3 })
    }

    @MainActor
    @Test("solid background is opaque")
    func solidBackground() throws {
        let spec = try Text3DSpec(
            text: "SOLID",
            material: .chrome,
            cameraMove: .pushIn,
            duration: try RationalTime(num: 1, den: 1),
            transparentBackground: false,
            backgroundColor: Text3DColor(red: 0.1, green: 0.2, blue: 0.3),
            width: 160,
            height: 90,
            frameRate: try RationalTime(num: 5, den: 1)
        )
        let composer = try Text3DFrameComposer(spec: spec)
        let buffer = try makeBuffer(width: 160, height: 90)
        try composer.draw(frame: 0, frameCount: 5, into: buffer)
        let stats = alphaStats(bytes(of: buffer))
        #expect(stats.transparent == 0)
        #expect(stats.opaque + stats.partial == 160 * 90)
    }

    @MainActor
    @Test("writes a real ProRes 4444 movie with an alpha channel")
    func writesMovie() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("text3d-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let spec = try Text3DSpec(
            text: "3D\nTEXT",
            material: .neon,
            cameraMove: .dramatic,
            duration: try RationalTime(num: 1, den: 1),
            width: 320,
            height: 180,
            frameRate: try RationalTime(num: 10, den: 1)
        )
        let url = directory.appendingPathComponent("title.mov")
        let output = try await Text3DRenderer().render(spec, to: url)
        #expect(output == url)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        #expect(tracks.count == 1)
        let size = try await tracks[0].load(.naturalSize)
        #expect(Int(size.width) == 320)
        #expect(Int(size.height) == 180)
        let descriptions = try await tracks[0].load(.formatDescriptions)
        #expect(!descriptions.isEmpty)
        if let description = descriptions.first {
            let subtype = CMFormatDescriptionGetMediaSubType(description)
            #expect(subtype == kCMVideoCodecType_AppleProRes4444)
        }
        let duration = try await asset.load(.duration)
        #expect(abs(CMTimeGetSeconds(duration) - 1.0) < 0.15)
        let reader = try AVAssetReader(asset: asset)
        let trackOutput = AVAssetReaderTrackOutput(
            track: tracks[0],
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA
            ]
        )
        reader.add(trackOutput)
        #expect(reader.startReading())
        var frames: [[UInt8]] = []
        while let sample = trackOutput.copyNextSampleBuffer() {
            if let buffer = CMSampleBufferGetImageBuffer(sample) {
                frames.append(bytes(of: buffer))
            }
        }
        #expect(frames.count == 10)
        let first = try #require(frames.first)
        let stats = alphaStats(first)
        #expect(stats.transparent > 10_000)
        #expect(stats.opaque + stats.partial > 100)
        // ProRes 4444 round-trips 8-bit BGRA alpha at 254 for opaque pixels.
        let maxAlpha = stride(from: 3, to: first.count, by: 4).map { first[$0] }.max() ?? 0
        #expect(maxAlpha >= 250)
        let cornerAlpha = first[3]
        #expect(cornerAlpha == 0)
    }
}

// swiftlint:enable function_body_length
