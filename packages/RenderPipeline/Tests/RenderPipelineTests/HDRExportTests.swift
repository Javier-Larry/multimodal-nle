// swiftlint:disable file_length type_body_length function_body_length
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import TimelineCore
import XCTest
@testable import RenderPipeline

private struct HDRVideoTrackInfo {
    let codec: FourCharCode
    let dimensions: CMVideoDimensions
    let extensions: [String: Any]
    let naturalSize: CGSize
    let nominalFrameRate: Float
    let duration: CMTime
    let formatDescriptionCount: Int
}

private struct HDRRawPixel {
    let lumaValue: UInt16
    let cbValue: UInt16
    let crValue: UInt16
    let pixelFormat: OSType
    let attachments: [String: Any]
}

private func makeHDRDirectory(_ name: String) throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("hdr-export-\(name)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func fileSize(at url: URL) throws -> Int64 {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return try XCTUnwrap(attributes[.size] as? NSNumber).int64Value
}

private func inspectVideoTrack(at url: URL) async throws -> HDRVideoTrackInfo {
    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let track = try XCTUnwrap(tracks.first, "Expected one HDR video track")
    let descriptions = try await track.load(.formatDescriptions)
    let format = try XCTUnwrap(descriptions.first, "Expected a video format description")
    let extensions = CMFormatDescriptionGetExtensions(format) as? [String: Any] ?? [:]
    let timeRange = try await track.load(.timeRange)
    return HDRVideoTrackInfo(
        codec: CMFormatDescriptionGetMediaSubType(format),
        dimensions: CMVideoFormatDescriptionGetDimensions(format),
        extensions: extensions,
        naturalSize: try await track.load(.naturalSize),
        nominalFrameRate: try await track.load(.nominalFrameRate),
        duration: timeRange.duration,
        formatDescriptionCount: descriptions.count
    )
}

/// Asserts the encoded track is genuinely 10-bit HEVC with explicit BT.2020 HDR tags.
private func assertHDRColorTags(
    _ info: HDRVideoTrackInfo,
    transferFunction: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    let extensions = info.extensions
    XCTAssertEqual(info.formatDescriptionCount, 1, "Expected a single HDR format description", file: file, line: line)
    XCTAssertEqual(info.codec, kCMVideoCodecType_HEVC, "Expected HEVC ('hvc1') codec", file: file, line: line)
    let bitsPerComponent = (extensions[kCMFormatDescriptionExtension_BitsPerComponent as String] as? NSNumber)?.intValue
    XCTAssertEqual(bitsPerComponent, 10, "Expected 10-bit HEVC, extensions: \(extensions.keys.sorted())", file: file, line: line)
    XCTAssertEqual(
        extensions[kCVImageBufferColorPrimariesKey as String] as? String,
        kCVImageBufferColorPrimaries_ITU_R_2020 as String,
        "Expected ITU-R BT.2020 primaries",
        file: file,
        line: line
    )
    XCTAssertEqual(
        extensions[kCVImageBufferTransferFunctionKey as String] as? String,
        transferFunction,
        "Unexpected transfer function tag",
        file: file,
        line: line
    )
    XCTAssertEqual(
        extensions[kCVImageBufferYCbCrMatrixKey as String] as? String,
        kCVImageBufferYCbCrMatrix_ITU_R_2020 as String,
        "Expected ITU-R BT.2020 non-constant luminance matrix",
        file: file,
        line: line
    )
    XCTAssertEqual(
        (extensions[kCMFormatDescriptionExtension_FullRangeVideo as String] as? NSNumber)?.boolValue,
        false,
        "Expected video-range (limited) 10-bit samples",
        file: file,
        line: line
    )
}

/// Decodes the encoded file back to a raw 10-bit bi-planar video-range sample
/// at the given normalized position (defaults to the frame center).
private func readRawPixel(
    at url: URL,
    seconds: Double,
    x xFraction: Double = 0.5,
    y yFraction: Double = 0.5
) async throws -> HDRRawPixel {
    let asset = AVURLAsset(url: url)
    let tracks = try await asset.loadTracks(withMediaType: .video)
    let track = try XCTUnwrap(tracks.first, "Expected video track")
    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = CMTimeRange(
        start: CMTime(seconds: seconds, preferredTimescale: 600),
        duration: CMTime(value: 1, timescale: 30)
    )
    let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange]
    )
    output.alwaysCopiesSampleData = false
    reader.add(output)
    XCTAssertTrue(reader.startReading(), "Reader failed to start: \(String(describing: reader.error))")
    let sample = try XCTUnwrap(output.copyNextSampleBuffer(), "Expected a decodable HDR sample at \(seconds)s")
    let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample), "Expected a pixel buffer")
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    XCTAssertEqual(CVPixelBufferGetPlaneCount(buffer), 2, "Expected bi-planar x420 10-bit sample")
    let lumaBase = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
    let chromaBase = try XCTUnwrap(CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
    let lumaRowStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) / MemoryLayout<UInt16>.size
    let chromaRowStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) / MemoryLayout<UInt16>.size
    let lumaPointer = lumaBase.assumingMemoryBound(to: UInt16.self)
    let sampleX = min(width - 1, max(0, Int(Double(width) * xFraction)))
    let sampleY = min(height - 1, max(0, Int(Double(height) * yFraction)))
    // 4:2:0 shares one Cb/Cr pair per 2x2 luma block, so chroma is sampled at half resolution.
    let chromaX = sampleX / 2
    let chromaY = sampleY / 2
    let chromaPointer = chromaBase.assumingMemoryBound(to: UInt16.self) + chromaY * chromaRowStride
    // x420 keeps 10-bit codes in the upper bits of each 16-bit word (P010-style).
    let lumaValue = lumaPointer[sampleY * lumaRowStride + sampleX] >> 6
    let cbValue = chromaPointer[2 * chromaX] >> 6
    let crValue = chromaPointer[2 * chromaX + 1] >> 6
    let attachments = CVBufferCopyAttachments(buffer, .shouldPropagate) as? [String: Any] ?? [:]
    return HDRRawPixel(
        lumaValue: lumaValue,
        cbValue: cbValue,
        crValue: crValue,
        pixelFormat: CVPixelBufferGetPixelFormatType(buffer),
        attachments: attachments
    )
}

private func solidPlan(assetID: AssetID, seconds: Int64) throws -> CompositionPlan {
    let range = try TimeRange(start: .zero, end: RationalTime(num: seconds, den: 1))
    let clip = try Clip(assetID: assetID, sourceRange: range, destRange: range)
    let sequence = try Sequence(name: "HDR Solid", tracks: [try Track(kind: .video, clips: [clip])])
    return try CompositionPlan.make(sequence: sequence)
}

private func videoWithAudioPlan(assetID: AssetID) throws -> CompositionPlan {
    let range = try TimeRange(start: .zero, end: RationalTime(num: 1, den: 2))
    let videoClip = try Clip(assetID: assetID, sourceRange: range, destRange: range)
    let audioClip = try Clip(assetID: assetID, sourceRange: range, destRange: range)
    let sequence = try Sequence(
        name: "HDR Audio",
        tracks: [
            try Track(kind: .video, clips: [videoClip]),
            try Track(kind: .audio, clips: [audioClip])
        ]
    )
    return try CompositionPlan.make(sequence: sequence)
}

final class HDRExportTests: XCTestCase {
    func testHLGKeyedCompositeExportsTenBitHEVCMOV() async throws {
        let directory = try makeHDRDirectory("hlg-keyed")
        defer { try? FileManager.default.removeItem(at: directory) }
        let foregroundURL = directory.appendingPathComponent("foreground.mov")
        let backgroundURL = directory.appendingPathComponent("background.mov")
        let size = CGSize(width: 320, height: 180)
        try await TestMediaFactory.makeGreenScreenVideo(at: foregroundURL, duration: 2, size: size, fps: 10)
        try await TestMediaFactory.makeSolidVideo(at: backgroundURL, color: .blue, duration: 2, size: size, fps: 10)

        let foregroundAsset = AssetID()
        let backgroundAsset = AssetID()
        let range = try TimeRange(start: .zero, end: RationalTime(num: 2, den: 1))
        let foreground = try Clip(
            assetID: foregroundAsset,
            sourceRange: range,
            destRange: range,
            chromaKey: try ClipChromaKey(keyColor: .green, tolerance: 0.2, softness: 0.1, spill: 0.8)
        )
        let background = try Clip(assetID: backgroundAsset, sourceRange: range, destRange: range)
        let sequence = try Sequence(
            name: "HDR Keyed",
            tracks: [
                try Track(kind: .video, clips: [foreground]),
                try Track(kind: .video, clips: [background])
            ]
        )
        let outputURL = directory.appendingPathComponent("hlg-keyed.mov")
        let settings = try HDREncodeSettings(
            transferFunction: .hlg,
            width: 320,
            height: 180,
            frameRate: try RationalTime(num: 30, den: 1),
            outputURL: outputURL,
            includesAudio: false
        )
        let result = try await HDRSequenceExporter().export(
            plan: try CompositionPlan.make(sequence: sequence),
            assets: [foregroundAsset: foregroundURL, backgroundAsset: backgroundURL],
            settings: settings
        )

        XCTAssertEqual(result.outputURL, outputURL)
        XCTAssertEqual(result.container, .mov)
        XCTAssertEqual(result.transferFunction, .hlg)
        XCTAssertEqual(result.frameCount, 60)
        XCTAssertEqual(result.width, 320)
        XCTAssertEqual(result.height, 180)
        XCTAssertEqual(result.duration, try RationalTime(num: 2, den: 1))
        XCTAssertFalse(result.includesAudio)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
        XCTAssertEqual(result.fileSize, try fileSize(at: outputURL))
        XCTAssertGreaterThan(result.fileSize, 1_000)

        let info = try await inspectVideoTrack(at: outputURL)
        assertHDRColorTags(info, transferFunction: kCVImageBufferTransferFunction_ITU_R_2100_HLG as String)
        XCTAssertEqual(info.dimensions.width, 320)
        XCTAssertEqual(info.dimensions.height, 180)
        XCTAssertEqual(info.naturalSize, size)
        XCTAssertEqual(info.duration.seconds, 2.0, accuracy: 0.05)
        XCTAssertEqual(Double(info.nominalFrameRate), 30.0, accuracy: 1.0)

        // The keyed red center must survive the Metal composite and the HDR encode.
        let center = try await readRawPixel(at: outputURL, seconds: 0.25, x: 0.5, y: 0.5)
        XCTAssertEqual(center.pixelFormat, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        XCTAssertEqual(
            center.attachments[kCVImageBufferTransferFunctionKey as String] as? String,
            kCVImageBufferTransferFunction_ITU_R_2100_HLG as String,
            "Decoded HDR sample should carry the HLG transfer attachment"
        )
        XCTAssertGreaterThan(
            Int(center.crValue),
            Int(center.cbValue) + 40,
            "Keyed red center should be Cr-dominant, got Cb=\(center.cbValue) Cr=\(center.crValue)"
        )
        XCTAssertGreaterThan(center.lumaValue, 250, "HLG red center should sit above black")

        // The blue background corner stays blue: Cb-dominant, not green-screen green.
        let corner = try await readRawPixel(at: outputURL, seconds: 1.5, x: 0.1, y: 0.1)
        XCTAssertGreaterThan(
            Int(corner.cbValue),
            Int(corner.crValue) + 40,
            "Blue background corner should be Cb-dominant, got Cb=\(corner.cbValue) Cr=\(corner.crValue)"
        )
        XCTAssertGreaterThan(corner.lumaValue, 150, "HLG blue should sit above black")
    }

    func testPQWhiteExportsTenBitHEVCMP4WithST2084Tag() async throws {
        let directory = try makeHDRDirectory("pq-white")
        defer { try? FileManager.default.removeItem(at: directory) }
        let assetID = AssetID()
        let mediaURL = directory.appendingPathComponent("white.mov")
        try await TestMediaFactory.makeSolidVideo(
            at: mediaURL,
            color: TestMediaColor(red: 255, green: 255, blue: 255),
            duration: 1.0,
            size: CGSize(width: 160, height: 120),
            fps: 10
        )
        let outputURL = directory.appendingPathComponent("pq-white.mp4")
        let settings = try HDREncodeSettings(
            transferFunction: .pq,
            width: 160,
            height: 120,
            frameRate: try RationalTime(num: 30, den: 1),
            outputURL: outputURL,
            includesAudio: false
        )
        XCTAssertEqual(settings.container, .mp4, "Container should be inferred from the .mp4 extension")
        let result = try await HDRSequenceExporter().export(
            plan: try solidPlan(assetID: assetID, seconds: 1),
            assets: [assetID: mediaURL],
            settings: settings
        )

        XCTAssertEqual(result.outputURL, outputURL)
        XCTAssertEqual(result.container, .mp4)
        XCTAssertEqual(result.transferFunction, .pq)
        XCTAssertEqual(result.frameCount, 30)
        XCTAssertFalse(result.includesAudio)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
        XCTAssertEqual(result.fileSize, try fileSize(at: outputURL))
        XCTAssertGreaterThan(result.fileSize, 500)

        let info = try await inspectVideoTrack(at: outputURL)
        assertHDRColorTags(info, transferFunction: kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String)
        XCTAssertEqual(info.dimensions.width, 160)
        XCTAssertEqual(info.dimensions.height, 120)
        XCTAssertEqual(info.duration.seconds, 1.0, accuracy: 0.05)
        XCTAssertEqual(Double(info.nominalFrameRate), 30.0, accuracy: 1.0)

        // SDR white (100 nits) maps to PQ signal ~0.5087, i.e. code value ~509 in 10-bit video range.
        let pixel = try await readRawPixel(at: outputURL, seconds: 0.5)
        XCTAssertEqual(pixel.pixelFormat, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        XCTAssertEqual(
            pixel.attachments[kCVImageBufferTransferFunctionKey as String] as? String,
            kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String,
            "Decoded HDR sample should carry the PQ transfer attachment"
        )
        XCTAssertEqual(Int(pixel.lumaValue), 509, accuracy: 10, "PQ white luma out of range: \(pixel.lumaValue)")
        XCTAssertEqual(Int(pixel.cbValue), 512, accuracy: 6, "White should be chroma-neutral, got Cb=\(pixel.cbValue)")
        XCTAssertEqual(Int(pixel.crValue), 512, accuracy: 6, "White should be chroma-neutral, got Cr=\(pixel.crValue)")
    }

    func testPQBlueSolidKeepsBT2020ChromaInMOV() async throws {
        let directory = try makeHDRDirectory("pq-blue")
        defer { try? FileManager.default.removeItem(at: directory) }
        let assetID = AssetID()
        let mediaURL = directory.appendingPathComponent("blue.mov")
        try await TestMediaFactory.makeSolidVideo(
            at: mediaURL,
            color: .blue,
            duration: 1.0,
            size: CGSize(width: 160, height: 120),
            fps: 10
        )
        let outputURL = directory.appendingPathComponent("pq-blue.mov")
        let settings = try HDREncodeSettings(
            transferFunction: .pq,
            container: .mov,
            width: 160,
            height: 120,
            frameRate: try RationalTime(num: 30, den: 1),
            outputURL: outputURL,
            includesAudio: false
        )
        let result = try await HDRSequenceExporter().export(
            plan: try solidPlan(assetID: assetID, seconds: 1),
            assets: [assetID: mediaURL],
            settings: settings
        )
        XCTAssertEqual(result.container, .mov)
        XCTAssertEqual(result.transferFunction, .pq)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))

        let info = try await inspectVideoTrack(at: outputURL)
        assertHDRColorTags(info, transferFunction: kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String)

        // Pure sRGB blue in BT.2020 PQ: Cb well above neutral, Cr neutral, dark luma (~192).
        let pixel = try await readRawPixel(at: outputURL, seconds: 0.25)
        XCTAssertEqual(pixel.pixelFormat, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        XCTAssertEqual(Int(pixel.cbValue), 654, accuracy: 14, "Blue should be Cb-dominant, got Cb=\(pixel.cbValue)")
        XCTAssertEqual(Int(pixel.crValue), 536, accuracy: 14, "PQ blue Cr out of range: \(pixel.crValue)")
        XCTAssertEqual(Int(pixel.lumaValue), 238, accuracy: 14, "PQ blue luma out of range: \(pixel.lumaValue)")
    }

    func testHLGAudioIsMixedWhenRequestedAndOmittedWhenDisabled() async throws {
        let directory = try makeHDRDirectory("hlg-audio")
        defer { try? FileManager.default.removeItem(at: directory) }
        let assetID = AssetID()
        let mediaURL = directory.appendingPathComponent("talk.mov")
        try await TestMediaFactory.makeVideoWithAudio(
            at: mediaURL,
            duration: 0.5,
            size: CGSize(width: 160, height: 120),
            fps: 10
        )
        let plan = try videoWithAudioPlan(assetID: assetID)

        let audioOutputURL = directory.appendingPathComponent("hlg-audio.mov")
        let audioSettings = try HDREncodeSettings(
            transferFunction: .hlg,
            width: 160,
            height: 120,
            frameRate: try RationalTime(num: 30, den: 1),
            outputURL: audioOutputURL,
            includesAudio: true
        )
        let audioResult = try await HDRSequenceExporter().export(
            plan: plan,
            assets: [assetID: mediaURL],
            settings: audioSettings
        )
        XCTAssertTrue(audioResult.includesAudio, "Audio track should be written when requested and available")
        XCTAssertEqual(audioResult.frameCount, 15)
        let audioAsset = AVURLAsset(url: audioOutputURL)
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1, "Expected one AAC audio track")
        let audioTrack = try XCTUnwrap(audioTracks.first)
        let audioDescriptions = try await audioTrack.load(.formatDescriptions)
        let audioFormat = try XCTUnwrap(audioDescriptions.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaType(audioFormat), kCMMediaType_Audio)
        let streamDescription = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(audioFormat)?.pointee)
        XCTAssertEqual(streamDescription.mSampleRate, 48_000, accuracy: 1)
        XCTAssertEqual(streamDescription.mChannelsPerFrame, 2)
        let exported = try await exportedAudioSamples(url: audioOutputURL)
        XCTAssertGreaterThan(exported.channels, 0)
        XCTAssertGreaterThan(exported.samples.count, 0)
        let rms = sqrt(exported.samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(exported.samples.count))
        XCTAssertGreaterThan(rms, 0.01, "Mixed audio should not be silent, RMS was \(rms)")
        let videoInfo = try await inspectVideoTrack(at: audioOutputURL)
        assertHDRColorTags(videoInfo, transferFunction: kCVImageBufferTransferFunction_ITU_R_2100_HLG as String)

        let silentOutputURL = directory.appendingPathComponent("hlg-silent.mov")
        let silentSettings = try HDREncodeSettings(
            transferFunction: .hlg,
            width: 160,
            height: 120,
            frameRate: try RationalTime(num: 30, den: 1),
            outputURL: silentOutputURL,
            includesAudio: false
        )
        let silentResult = try await HDRSequenceExporter().export(
            plan: plan,
            assets: [assetID: mediaURL],
            settings: silentSettings
        )
        XCTAssertFalse(silentResult.includesAudio)
        let silentAsset = AVURLAsset(url: silentOutputURL)
        let silentAudioTracks = try await silentAsset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(silentAudioTracks.isEmpty, "Audio must be omitted when includesAudio is false")
    }

    func testInvalidSettingsAndInputsThrow() async throws {
        let directory = try makeHDRDirectory("invalid")
        defer { try? FileManager.default.removeItem(at: directory) }
        let movURL = directory.appendingPathComponent("out.mov")
        let mp4URL = directory.appendingPathComponent("out.mp4")
        let aviURL = directory.appendingPathComponent("out.avi")

        XCTAssertThrowsError(try HDREncodeSettings(transferFunction: .hlg, width: 0, height: 120, outputURL: movURL)) { error in
            XCTAssertEqual(error as? HDRExportError, .invalidDimensions(width: 0, height: 120))
        }
        XCTAssertThrowsError(try HDREncodeSettings(transferFunction: .hlg, width: 161, height: 120, outputURL: movURL)) { error in
            XCTAssertEqual(error as? HDRExportError, .invalidDimensions(width: 161, height: 120))
        }
        XCTAssertThrowsError(try HDREncodeSettings(transferFunction: .pq, width: 160, height: 121, outputURL: mp4URL)) { error in
            XCTAssertEqual(error as? HDRExportError, .invalidDimensions(width: 160, height: 121))
        }
        XCTAssertThrowsError(try HDREncodeSettings(
            transferFunction: .pq,
            width: 160,
            height: 120,
            frameRate: try RationalTime(num: 0, den: 1),
            outputURL: movURL
        )) { error in
            XCTAssertEqual(error as? HDRExportError, .invalidFrameRate)
        }
        XCTAssertThrowsError(try HDREncodeSettings(
            transferFunction: .hlg,
            width: 160,
            height: 120,
            outputURL: movURL,
            averageBitRate: 1_000
        )) { error in
            XCTAssertEqual(error as? HDRExportError, .invalidBitRate)
        }
        XCTAssertThrowsError(try HDREncodeSettings(
            transferFunction: .hlg,
            container: .mov,
            width: 160,
            height: 120,
            outputURL: mp4URL
        )) { error in
            XCTAssertEqual(error as? HDRExportError, .outputExtensionMismatch(container: .mov, pathExtension: "mp4"))
        }
        XCTAssertThrowsError(try HDREncodeSettings(transferFunction: .hlg, width: 160, height: 120, outputURL: aviURL)) { error in
            XCTAssertEqual(error as? HDRExportError, .unsupportedContainer("avi"))
        }

        // Valid settings infer the container from the extension and derive defaults.
        let inferred = try HDREncodeSettings(
            transferFunction: .hlg,
            width: 160,
            height: 120,
            frameRate: try RationalTime(num: 30, den: 1),
            outputURL: movURL
        )
        XCTAssertEqual(inferred.container, .mov)
        XCTAssertEqual(inferred.averageBitRate, 1_000_000)
        XCTAssertEqual(inferred.frameCount(for: try RationalTime(num: 2, den: 1)), 60)
        XCTAssertEqual(inferred.frameCount(for: try RationalTime(num: 1, den: 60)), 1)
        XCTAssertEqual(inferred.frameDuration, CMTime(value: 1, timescale: 30))
        XCTAssertEqual(HDRTransferFunction.allCases, [.hlg, .pq])
        XCTAssertEqual(HDRContainer.allCases, [.mov, .mp4])

        // Export-level validation: an empty timeline and a missing asset fail before any file is finalized.
        let emptyPlan = CompositionPlan(videoSegments: [], duration: .zero)
        do {
            _ = try await HDRSequenceExporter().export(plan: emptyPlan, assets: [:], settings: inferred)
            XCTFail("Expected emptyTimeline")
        } catch let error as HDRExportError {
            XCTAssertEqual(error, .emptyTimeline)
        }
        let missingAsset = AssetID()
        let missingPlan = try solidPlan(assetID: missingAsset, seconds: 1)
        do {
            _ = try await HDRSequenceExporter().export(plan: missingPlan, assets: [:], settings: inferred)
            XCTFail("Expected buildFailed")
        } catch let error as HDRExportError {
            guard case .buildFailed = error else {
                XCTFail("Expected buildFailed, got \(error)")
                return
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: movURL.path), "Failed exports must not leave output behind")
    }

    func testColorScienceMatchesReferenceStandards() {
        XCTAssertEqual(HDRColorScience.hlgOETF(sceneLinear: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(HDRColorScience.hlgOETF(sceneLinear: 1), 1, accuracy: 1e-3)
        XCTAssertEqual(HDRColorScience.hlgSignal(forReferenceLinear: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(HDRColorScience.hlgSignal(forReferenceLinear: 1), 0.75, accuracy: 0.005)
        // PQ black sits a hair above zero (c1 term): ~7.3e-7 signal, i.e. code value 64.
        XCTAssertEqual(HDRColorScience.pqSignal(forReferenceLinear: 0), 0, accuracy: 1e-5)
        XCTAssertEqual(HDRColorScience.pqSignal(forReferenceLinear: 1), 0.5087, accuracy: 0.005)
        XCTAssertGreaterThan(
            HDRColorScience.pqSignal(forReferenceLinear: 4),
            HDRColorScience.pqSignal(forReferenceLinear: 1),
            "PQ signal must grow monotonically above reference white"
        )
        XCTAssertEqual(HDRColorScience.srgbToLinear(0), 0, accuracy: 1e-12)
        XCTAssertEqual(HDRColorScience.srgbToLinear(1), 1, accuracy: 1e-9)
        XCTAssertEqual(HDRColorScience.srgbToLinear(0.5), 0.2140, accuracy: 0.001)
    }
}
// swiftlint:enable file_length type_body_length function_body_length
