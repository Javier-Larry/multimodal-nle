import AVFoundation
import Foundation
import TimelineCore

/// Exports a `CompositionPlan` through AVFoundation's built-in renderer.
///
/// This is the M4 fast path: no effects, but it already carries multiple tracks,
/// gaps, and the audio embedded in video clips. The Metal compositor will
/// replace the video-composition instructions later without changing callers.
@MainActor
public final class SequenceExporter {
    private let builder = AVCompositionBuilder()
    private var session: AVAssetExportSession?
    private var isCancelled = false

    public init() {}

    public func cancel() {
        isCancelled = true
        session?.cancelExport()
    }

    public func export(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: ExportSettings,
        progress: (@MainActor (Double) -> Void)? = nil
    ) async throws -> ExportResult {
        guard !plan.videoTracks.isEmpty else {
            throw ExportError.emptyTimeline
        }
        isCancelled = false
        try prepareOutput(at: settings.outputURL)

        let exportSession = try await makeSession(
            plan: plan,
            assets: assets,
            settings: settings
        )
        session = exportSession
        defer {
            session = nil
            isCancelled = false
        }

        let progressTask = startProgressPolling(exportSession, progress: progress)
        var exportFailure: (any Error)?
        do {
            try await runExport(exportSession, settings: settings)
        } catch {
            exportFailure = error
        }
        progressTask.cancel()

        if isCancelled || exportSession.status == .cancelled {
            removeOutput(at: settings.outputURL)
            throw ExportError.cancelled
        }
        if let exportFailure {
            removeOutput(at: settings.outputURL)
            throw ExportError.exportFailed(exportFailure.localizedDescription)
        }
        try ensureCompleted(exportSession, settings: settings)

        progress?(1)
        let loudness = try? await LoudnessAnalyzer.analyze(url: settings.outputURL)
        return try makeResult(
            plan: plan,
            settings: settings,
            loudness: loudness
        )
    }

    private func makeSession(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: ExportSettings
    ) async throws -> AVAssetExportSession {
        let build = try await builder.makeBuild(plan: plan, assets: assets)
        let videoComposition = RenderPlanBuilder.makeVideoComposition(
            build: build,
            plan: plan,
            settings: settings.renderSettings
        )
        try Task.checkCancellation()
        guard !isCancelled else {
            throw ExportError.cancelled
        }
        guard
            let exportSession = AVAssetExportSession(
                asset: build.composition,
                presetName: settings.codec.presetName
            )
        else {
            throw ExportError.unsupportedCodec(settings.codec)
        }

        exportSession.videoComposition = videoComposition
        if let audioMix = AVCompositionBuilder.makeAudioMix(build: build) {
            exportSession.audioMix = audioMix
        }
        if plan.allAudioTracks.joined().contains(where: { !$0.speed.isNormal }) {
            exportSession.audioTimePitchAlgorithm = .spectral
        }
        exportSession.shouldOptimizeForNetworkUse = settings.codec == .h264
            || settings.codec == .hevc
        exportSession.timeRange = CMTimeRange(
            start: .zero,
            duration: MediaTime.cmTime(plan.duration)
        )
        return exportSession
    }

    private func runExport(
        _ exportSession: AVAssetExportSession,
        settings: ExportSettings
    ) async throws {
        exportSession.outputURL = settings.outputURL
        exportSession.outputFileType = settings.codec.fileType
        await withCheckedContinuation { continuation in
            exportSession.exportAsynchronously {
                continuation.resume()
            }
        }
    }

    private func ensureCompleted(
        _ exportSession: AVAssetExportSession,
        settings: ExportSettings
    ) throws {
        guard exportSession.status == .completed else {
            let message = exportSession.error?.localizedDescription ?? "Export failed."
            removeOutput(at: settings.outputURL)
            throw ExportError.exportFailed(message)
        }
        guard FileManager.default.fileExists(atPath: settings.outputURL.path) else {
            throw ExportError.outputUnavailable(settings.outputURL)
        }
    }

    private func makeResult(
        plan: CompositionPlan,
        settings: ExportSettings,
        loudness: LoudnessReport?
    ) throws -> ExportResult {
        ExportResult(
            url: settings.outputURL,
            codec: settings.codec,
            width: settings.width,
            height: settings.height,
            frameRate: settings.frameRate,
            duration: plan.duration,
            fileSize: try fileSize(at: settings.outputURL),
            loudness: loudness
        )
    }

    private func startProgressPolling(
        _ exportSession: AVAssetExportSession,
        progress: (@MainActor (Double) -> Void)?
    ) -> Task<Void, Never> {
        Task { @MainActor in
            while !Task.isCancelled,
                exportSession.status == .waiting || exportSession.status == .exporting {
                progress?(min(max(Double(exportSession.progress), 0), 1))
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private func prepareOutput(at url: URL) throws {
        let manager = FileManager.default
        do {
            try manager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } catch {
            throw ExportError.outputUnavailable(url)
        }
        guard manager.fileExists(atPath: url.path) else { return }
        do {
            try manager.removeItem(at: url)
        } catch {
            throw ExportError.outputUnavailable(url)
        }
    }

    private func removeOutput(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private func fileSize(at url: URL) throws -> Int64 {
        do {
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            return Int64(values.fileSize ?? 0)
        } catch {
            throw ExportError.outputUnavailable(url)
        }
    }
}
