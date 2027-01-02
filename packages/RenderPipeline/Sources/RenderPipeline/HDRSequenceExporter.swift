// swiftlint:disable file_length
import AudioToolbox
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import TimelineCore
import VideoToolbox

/// Exports a `CompositionPlan` to a 10-bit HEVC file with explicit HDR color
/// metadata (BT.2020 primaries/matrix, HLG or PQ transfer function).
///
/// Frames are rendered through the regular timeline Metal composite path
/// (`AVCompositionBuilder` + `RenderPlanBuilder` + `MetalVideoCompositor`),
/// converted from BGRA8 working pixels to 10-bit 4:2:0 video-range Y'CbCr with
/// the selected transfer function, tagged with color attachments, and encoded
/// as HEVC Main 10. Timeline audio is mixed and encoded as AAC when present.
@MainActor
public final class HDRSequenceExporter {
    private let cancellation = HDRCancellationFlag()

    public init() {}

    /// Requests cancellation of the in-flight export. The exporter removes the
    /// partial output file and throws `HDRExportError.cancelled`.
    public func cancel() {
        cancellation.cancel()
    }

    /// Exports `plan` to `settings.outputURL`.
    ///
    /// - Parameters:
    ///   - plan: Timeline composition, including nested-sequence expansion.
    ///   - assets: Source media URLs keyed by asset ID.
    ///   - settings: Validated HDR encode settings.
    ///   - progress: Optional main-actor progress callback in `0...1`.
    public func export(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: HDREncodeSettings,
        progress: (@MainActor (Double) -> Void)? = nil
    ) async throws -> HDRExportResult {
        cancellation.reset()
        guard !plan.videoTracks.isEmpty, plan.duration > .zero else {
            throw HDRExportError.emptyTimeline
        }
        try prepareOutput(at: settings.outputURL)
        let build: CompositionBuild
        do {
            build = try await AVCompositionBuilder().makeBuild(plan: plan, assets: assets)
        } catch let error as RenderPipelineError {
            throw HDRExportError.buildFailed(error)
        }
        let renderSettings = RenderSettings(
            validatedWidth: settings.width,
            height: settings.height,
            frameRate: settings.frameRate
        )
        let videoComposition = RenderPlanBuilder.makeVideoComposition(
            build: build,
            plan: plan,
            settings: renderSettings
        )
        let includesAudio = settings.includesAudio && !build.audioTracks.isEmpty
        let payload = HDRExportPayload(
            composition: build.composition,
            videoComposition: videoComposition,
            audioMix: includesAudio ? AVCompositionBuilder.makeAudioMix(build: build) : nil,
            duration: plan.duration,
            settings: settings,
            includesAudio: includesAudio,
            usesSpectralTimePitch: plan.allAudioTracks.joined().contains { !$0.speed.isNormal }
        )
        let progressBox = progress.map { HDRProgressBox(handler: $0) }
        return try await HDRExportWorker.run(
            payload: payload,
            progress: progressBox,
            cancellation: cancellation
        )
    }

    private func prepareOutput(at url: URL) throws {
        guard url.isFileURL else {
            throw HDRExportError.outputUnavailable(url)
        }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch {
            throw HDRExportError.outputUnavailable(url)
        }
    }
}

/// Cancellation shared between the main-actor exporter and the worker.
final class HDRCancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    func reset() {
        lock.lock()
        cancelled = false
        lock.unlock()
    }
}

/// Carries a main-actor progress closure across the worker boundary. The
/// handler is only ever invoked through `MainActor.run`.
private struct HDRProgressBox: @unchecked Sendable {
    let handler: @MainActor (Double) -> Void
}

/// Fully built AVFoundation objects handed from the main actor to the worker.
/// The composition and video composition are immutable once built here, so
/// reading them from the worker concurrently is safe.
private struct HDRExportPayload: @unchecked Sendable {
    let composition: AVMutableComposition
    let videoComposition: AVMutableVideoComposition
    let audioMix: AVAudioMix?
    let duration: RationalTime
    let settings: HDREncodeSettings
    let includesAudio: Bool
    let usesSpectralTimePitch: Bool
}

private enum HDRExportWorker {
    static func run(
        payload: HDRExportPayload,
        progress: HDRProgressBox?,
        cancellation: HDRCancellationFlag
    ) async throws -> HDRExportResult {
        let outputURL = payload.settings.outputURL
        let session: HDRExportSession
        do {
            session = try HDRExportSession(
                payload: payload,
                progress: progress,
                cancellation: cancellation
            )
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
        do {
            try session.start()
            let writtenFrames = try await session.writeVideo()
            try await session.writeAudio()
            return try await session.finish(writtenFrames: writtenFrames)
        } catch {
            session.abort()
            try? FileManager.default.removeItem(at: outputURL)
            if error is CancellationError {
                throw HDRExportError.cancelled
            }
            throw error
        }
    }
}

/// One in-flight HDR export. Created and used entirely on the cooperative
/// thread pool, never on the main actor.
private final class HDRExportSession { // swiftlint:disable:this type_body_length
    private let payload: HDRExportPayload
    private let progress: HDRProgressBox?
    private let cancellation: HDRCancellationFlag
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let videoReader: AVAssetReader
    private let videoOutput: AVAssetReaderVideoCompositionOutput
    private let audioInput: AVAssetWriterInput?
    private let audioReader: AVAssetReader?
    private let audioOutput: AVAssetReaderAudioMixOutput?
    private let converter: HDRPixelConverter
    private let expectedFrames: Int

    init( // swiftlint:disable:this function_body_length
        payload: HDRExportPayload,
        progress: HDRProgressBox?,
        cancellation: HDRCancellationFlag
    ) throws {
        let settings = payload.settings
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: settings.outputURL, fileType: settings.container.fileType)
        } catch {
            throw HDRExportError.outputUnavailable(settings.outputURL)
        }
        let videoTracks = payload.composition.tracks(withMediaType: .video)
        guard !videoTracks.isEmpty else {
            throw HDRExportError.emptyTimeline
        }
        let videoInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: Self.videoOutputSettings(settings)
        )
        videoInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: Self.pixelBufferAttributes(settings)
        )
        guard writer.canAdd(videoInput) else {
            throw HDRExportError.encoderUnavailable
        }
        writer.add(videoInput)

        let audioTracks = payload.includesAudio
            ? payload.composition.tracks(withMediaType: .audio)
            : []
        var audioInput: AVAssetWriterInput?
        var audioReader: AVAssetReader?
        var audioOutput: AVAssetReaderAudioMixOutput?
        if !audioTracks.isEmpty, let candidateReader = try? AVAssetReader(asset: payload.composition) {
            let candidateOutput = AVAssetReaderAudioMixOutput(
                audioTracks: audioTracks,
                audioSettings: Self.audioReaderSettings()
            )
            candidateOutput.audioMix = payload.audioMix
            if payload.usesSpectralTimePitch {
                candidateOutput.audioTimePitchAlgorithm = .spectral
            }
            candidateOutput.alwaysCopiesSampleData = false
            let candidateInput = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: Self.audioOutputSettings()
            )
            candidateInput.expectsMediaDataInRealTime = false
            if candidateReader.canAdd(candidateOutput), writer.canAdd(candidateInput) {
                candidateReader.add(candidateOutput)
                writer.add(candidateInput)
                audioInput = candidateInput
                audioReader = candidateReader
                audioOutput = candidateOutput
            }
        }

        let range = CMTimeRange(start: .zero, duration: MediaTime.cmTime(payload.duration))
        let videoReader: AVAssetReader
        do {
            videoReader = try AVAssetReader(asset: payload.composition)
        } catch {
            throw HDRExportError.pixelBufferUnavailable
        }
        let videoOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: videoTracks,
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        )
        videoOutput.videoComposition = payload.videoComposition
        videoOutput.alwaysCopiesSampleData = false
        guard videoReader.canAdd(videoOutput) else {
            throw HDRExportError.pixelBufferUnavailable
        }
        videoReader.add(videoOutput)
        videoReader.timeRange = range
        audioReader?.timeRange = range

        self.payload = payload
        self.progress = progress
        self.cancellation = cancellation
        self.writer = writer
        self.videoInput = videoInput
        self.adaptor = adaptor
        self.videoReader = videoReader
        self.videoOutput = videoOutput
        self.audioInput = audioInput
        self.audioReader = audioReader
        self.audioOutput = audioOutput
        self.converter = HDRPixelConverter(
            transferFunction: settings.transferFunction,
            width: settings.width,
            height: settings.height
        )
        self.expectedFrames = settings.frameCount(for: payload.duration)
    }

    func start() throws {
        try checkCancellation()
        guard writer.startWriting() else {
            throw HDRExportError.exportFailed(
                writer.error?.localizedDescription ?? "AVAssetWriter could not start writing."
            )
        }
        writer.startSession(atSourceTime: .zero)
        guard videoReader.startReading() else {
            writer.cancelWriting()
            throw HDRExportError.exportFailed(
                videoReader.error?.localizedDescription ?? "AVAssetReader could not start reading."
            )
        }
        if let audioReader {
            guard audioReader.startReading() else {
                videoReader.cancelReading()
                writer.cancelWriting()
                throw HDRExportError.exportFailed(
                    audioReader.error?.localizedDescription ?? "The audio reader could not start reading."
                )
            }
        }
    }

    func writeVideo() async throws -> Int {
        let videoShare = audioInput == nil ? 1.0 : 0.9
        var written = 0
        while let sample = videoOutput.copyNextSampleBuffer() {
            try checkCancellation()
            guard let source = CMSampleBufferGetImageBuffer(sample) else {
                throw HDRExportError.pixelBufferUnavailable
            }
            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sample)
            try await waitUntilReady(videoInput)
            let destination = try makeDestinationBuffer()
            try converter.convert(source: source, into: destination)
            Self.attachColorMetadata(
                to: destination,
                transferFunction: payload.settings.transferFunction
            )
            guard adaptor.append(destination, withPresentationTime: presentationTime) else {
                throw HDRExportError.exportFailed(
                    writer.error?.localizedDescription ?? "The encoder rejected a video frame."
                )
            }
            written += 1
            let fraction = Double(min(written, expectedFrames)) / Double(expectedFrames)
            await report(fraction * videoShare)
        }
        if videoReader.status == .failed {
            throw HDRExportError.exportFailed(
                videoReader.error?.localizedDescription ?? "Video decoding failed."
            )
        }
        videoInput.markAsFinished()
        return written
    }

    func writeAudio() async throws {
        guard let audioInput, let audioOutput else {
            return
        }
        while let sample = audioOutput.copyNextSampleBuffer() {
            try checkCancellation()
            try await waitUntilReady(audioInput)
            guard audioInput.append(sample) else {
                throw HDRExportError.exportFailed(
                    writer.error?.localizedDescription ?? "The encoder rejected an audio sample."
                )
            }
        }
        if let audioReader, audioReader.status == .failed {
            throw HDRExportError.exportFailed(
                audioReader.error?.localizedDescription ?? "Audio decoding failed."
            )
        }
        audioInput.markAsFinished()
    }

    func finish(writtenFrames: Int) async throws -> HDRExportResult {
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }
        guard writer.status == .completed else {
            throw HDRExportError.exportFailed(
                writer.error?.localizedDescription ?? "AVAssetWriter did not complete."
            )
        }
        await report(1.0)
        let outputURL = payload.settings.outputURL
        var fileSize: Int64 = 0
        if let attributes = try? FileManager.default.attributesOfItem(atPath: outputURL.path),
           let size = attributes[.size] as? NSNumber {
            fileSize = size.int64Value
        }
        let settings = payload.settings
        return HDRExportResult(
            outputURL: outputURL,
            duration: payload.duration,
            width: settings.width,
            height: settings.height,
            frameRate: settings.frameRate,
            transferFunction: settings.transferFunction,
            container: settings.container,
            frameCount: writtenFrames,
            fileSize: fileSize,
            includesAudio: audioInput != nil
        )
    }

    /// Cancels the writer/readers after a failure so the output can be removed.
    func abort() {
        videoReader.cancelReading()
        audioReader?.cancelReading()
        if writer.status == .writing {
            writer.cancelWriting()
        }
    }

    private func checkCancellation() throws {
        if cancellation.isCancelled || Task.isCancelled {
            throw HDRExportError.cancelled
        }
    }

    private func waitUntilReady(_ input: AVAssetWriterInput) async throws {
        while !input.isReadyForMoreMediaData {
            try checkCancellation()
            try await Task.sleep(for: .milliseconds(4))
        }
        try checkCancellation()
    }

    private func report(_ value: Double) async {
        guard let progress else {
            return
        }
        let clamped = min(max(value, 0), 1)
        await MainActor.run {
            progress.handler(clamped)
        }
    }

    private func makeDestinationBuffer() throws -> CVPixelBuffer {
        let settings = payload.settings
        if let pool = adaptor.pixelBufferPool {
            var pooled: CVPixelBuffer?
            if CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pooled) == kCVReturnSuccess,
               let buffer = pooled,
               CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
               CVPixelBufferGetWidth(buffer) == settings.width,
               CVPixelBufferGetHeight(buffer) == settings.height {
                return buffer
            }
        }
        var buffer: CVPixelBuffer?
        let attributes = Self.pixelBufferAttributes(settings) as CFDictionary
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            settings.width,
            settings.height,
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
            attributes,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw HDRExportError.pixelBufferUnavailable
        }
        return buffer
    }

    private static func attachColorMetadata(
        to buffer: CVPixelBuffer,
        transferFunction: HDRTransferFunction
    ) {
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferColorPrimariesKey,
            kCVImageBufferColorPrimaries_ITU_R_2020,
            .shouldPropagate
        )
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferTransferFunctionKey,
            transferFunction.coreVideoTransferFunction,
            .shouldPropagate
        )
        CVBufferSetAttachment(
            buffer,
            kCVImageBufferYCbCrMatrixKey,
            kCVImageBufferYCbCrMatrix_ITU_R_2020,
            .shouldPropagate
        )
    }

    private static func videoOutputSettings(_ settings: HDREncodeSettings) -> [String: Any] {
        let fps = Double(settings.frameRate.num) / Double(settings.frameRate.den)
        let colorProperties: [String: Any] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
            AVVideoTransferFunctionKey: settings.transferFunction.videoTransferFunction,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020
        ]
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: settings.averageBitRate,
            AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String,
            AVVideoExpectedSourceFrameRateKey: Int(ceil(fps)),
            AVVideoMaxKeyFrameIntervalKey: Int(ceil(fps * 2))
        ]
        return [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: settings.width,
            AVVideoHeightKey: settings.height,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: colorProperties
        ]
    }

    private static func pixelBufferAttributes(_ settings: HDREncodeSettings) -> [String: Any] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: settings.width,
            kCVPixelBufferHeightKey as String: settings.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]
    }

    private static func audioReaderSettings() -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 48_000.0,
            AVNumberOfChannelsKey: 2
        ]
    }

    private static func audioOutputSettings() -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000.0,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000
        ]
    }
}
