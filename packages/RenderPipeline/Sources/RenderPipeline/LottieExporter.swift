// swiftlint:disable function_body_length
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation

/// Options for writing a Lottie composition to a movie. Frames are Lottie's
/// native unit; frame ranges are composition frames and `duration` is seconds.
public struct LottieExportOptions: Equatable, Sendable {
    /// Output width in pixels; defaults to the document width.
    public var width: Int?
    /// Output height in pixels; defaults to the document height.
    public var height: Int?
    /// First composition frame to render; defaults to `document.inPoint`.
    public var startFrame: Double?
    /// Exclusive end composition frame; defaults to `document.outPoint`.
    public var endFrame: Double?
    /// Clip duration in seconds. When set, it overrides `endFrame` and the end
    /// frame is derived from `startFrame` and the document frame rate.
    public var duration: Double?
    /// Output frame rate; defaults to the document frame rate. Frames are
    /// resampled from the composition when the two rates differ.
    public var frameRate: Double?

    public init(
        width: Int? = nil,
        height: Int? = nil,
        startFrame: Double? = nil,
        endFrame: Double? = nil,
        duration: Double? = nil,
        frameRate: Double? = nil
    ) {
        self.width = width
        self.height = height
        self.startFrame = startFrame
        self.endFrame = endFrame
        self.duration = duration
        self.frameRate = frameRate
    }

    /// Export the whole composition at its native size and frame rate.
    public static let `default` = LottieExportOptions()
}

/// Writes a `LottieDocument` frame range as a transparent ProRes 4444 `.mov`.
///
/// Frames are drawn through `LottieCanvas`, the same CoreGraphics path used by
/// `LottieRenderer`, so exported frames match still renders. The writer follows
/// the repository's AVAssetWriter pattern: BGRA pixel buffers from the input's
/// pool, 600-timescale presentation timestamps, and an awaited async finish.
public struct LottieExporter: Sendable {
    public init() {}

    /// Exports a frame range (or whole composition) to a `.mov` at `url`.
    /// Any existing file at `url` is replaced; a failed export removes the
    /// partial output. Returns `url` for chaining.
    @discardableResult
    public func export(
        _ document: LottieDocument,
        to url: URL,
        options: LottieExportOptions = LottieExportOptions()
    ) async throws(LottieError) -> URL {
        let plan = try LottieExportPlan(document: document, options: options)
        let fileManager = FileManager.default
        do {
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            throw .cannotWrite
        }
        do {
            try await write(document: document, plan: plan, to: url)
        } catch {
            try? fileManager.removeItem(at: url)
            throw error
        }
        return url
    }

    /// Exports frames in `[startFrame, endFrame)`.
    @discardableResult
    public func export(
        _ document: LottieDocument,
        to url: URL,
        startFrame: Double,
        endFrame: Double,
        width: Int? = nil,
        height: Int? = nil,
        frameRate: Double? = nil
    ) async throws(LottieError) -> URL {
        let options = LottieExportOptions(
            width: width,
            height: height,
            startFrame: startFrame,
            endFrame: endFrame,
            frameRate: frameRate
        )
        return try await export(document, to: url, options: options)
    }

    /// Exports `duration` seconds starting at `startFrame`.
    @discardableResult
    public func export(
        _ document: LottieDocument,
        to url: URL,
        startFrame: Double,
        duration: Double,
        width: Int? = nil,
        height: Int? = nil,
        frameRate: Double? = nil
    ) async throws(LottieError) -> URL {
        let options = LottieExportOptions(
            width: width,
            height: height,
            startFrame: startFrame,
            duration: duration,
            frameRate: frameRate
        )
        return try await export(document, to: url, options: options)
    }

    private func write(document: LottieDocument, plan: LottieExportPlan, to url: URL) async throws(LottieError) {
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        } catch {
            throw .cannotWrite
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.proRes4444,
            AVVideoWidthKey: plan.width,
            AVVideoHeightKey: plan.height
        ])
        input.expectsMediaDataInRealTime = false
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: plan.width,
            kCVPixelBufferHeightKey as String: plan.height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as CFDictionary
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        guard writer.canAdd(input) else { throw .writerFailed }
        writer.add(input)
        guard writer.startWriting() else { throw .writerFailed }
        writer.startSession(atSourceTime: .zero)
        defer {
            if writer.status == .writing {
                writer.cancelWriting()
            }
        }
        for index in 0..<plan.frameCount {
            if Task.isCancelled { throw .cancelled }
            while !input.isReadyForMoreMediaData {
                if Task.isCancelled { throw .cancelled }
                try? await Task.sleep(for: .milliseconds(4))
            }
            let buffer = try makePixelBuffer(adaptor: adaptor, width: plan.width, height: plan.height)
            try draw(
                document: document,
                frame: plan.compositionFrame(for: index),
                width: plan.width,
                height: plan.height,
                into: buffer
            )
            guard adaptor.append(buffer, withPresentationTime: plan.presentationTime(for: index)) else {
                throw .writerFailed
            }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: plan.duration)
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else {
            throw .writerFailed
        }
    }

    private func makePixelBuffer(
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        width: Int,
        height: Int
    ) throws(LottieError) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool {
            let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
            if status == kCVReturnSuccess, let buffer { return buffer }
        }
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
        guard status == kCVReturnSuccess, let buffer else { throw .writerFailed }
        return buffer
    }

    private func draw(
        document: LottieDocument,
        frame: Double,
        width: Int,
        height: Int,
        into buffer: CVPixelBuffer
    ) throws(LottieError) {
        let lockStatus = CVPixelBufferLockBaseAddress(buffer, [])
        guard lockStatus == kCVReturnSuccess else { throw .renderFailed }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(
                  data: baseAddress,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            throw .renderFailed
        }
        try LottieCanvas.draw(document: document, frame: frame, into: context, width: width, height: height)
    }
}

/// Validated export parameters derived from a document and options.
private struct LottieExportPlan {
    let width: Int
    let height: Int
    let outputFrameRate: Double
    let documentFrameRate: Double
    let startFrame: Double
    let endFrame: Double
    let frameCount: Int

    init(document: LottieDocument, options: LottieExportOptions) throws(LottieError) {
        guard document.width > 0, document.height > 0, document.frameRate > 0, document.frameRate.isFinite else {
            throw .invalidDocument("document has non-positive dimensions or frame rate")
        }
        let width = options.width ?? document.width
        let height = options.height ?? document.height
        guard (1...LottieCanvas.maximumDimension).contains(width),
              (1...LottieCanvas.maximumDimension).contains(height) else {
            throw .invalidRenderSize
        }
        self.width = width
        self.height = height
        let frameRate = options.frameRate ?? document.frameRate
        guard frameRate.isFinite, frameRate > 0, frameRate <= 240 else {
            throw .invalidExportRange
        }
        let start = options.startFrame ?? document.inPoint
        guard start.isFinite else { throw .invalidExportRange }
        let end: Double
        if let duration = options.duration {
            guard duration.isFinite, duration > 0 else { throw .invalidExportRange }
            end = start + duration * document.frameRate
        } else {
            end = options.endFrame ?? document.outPoint
        }
        guard end.isFinite, end > start else { throw .invalidExportRange }
        let seconds = (end - start) / document.frameRate
        guard seconds > 0, seconds <= 600 else { throw .invalidExportRange }
        let count = max(1, Int((seconds * frameRate).rounded()))
        guard count <= 36_000 else { throw .invalidExportRange }
        self.outputFrameRate = frameRate
        self.documentFrameRate = document.frameRate
        self.startFrame = start
        self.endFrame = end
        self.frameCount = count
    }

    /// Composition frame sampled for output frame `index`.
    func compositionFrame(for index: Int) -> Double {
        startFrame + (Double(index) / outputFrameRate) * documentFrameRate
    }

    /// Presentation timestamp from the output frame index (600 timescale, like
    /// the 3D text renderer, so common frame rates land on exact ticks).
    func presentationTime(for index: Int) -> CMTime {
        let timescale: Int32 = 600
        let ticks = (Double(index) / outputFrameRate * Double(timescale)).rounded()
        return CMTime(value: Int64(ticks), timescale: timescale)
    }

    var duration: CMTime {
        let timescale: Int32 = 600
        let ticks = (Double(frameCount) / outputFrameRate * Double(timescale)).rounded()
        return CMTime(value: Int64(ticks), timescale: timescale)
    }
}
// swiftlint:enable function_body_length
