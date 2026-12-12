import AppKit
import AVFoundation
import Foundation
import TimelineCore

/// Lazily produces timeline thumbnails and real audio peaks.
///
/// The canvas is synchronous, so it only reads cached values; generation runs
/// in the background and asks the canvas to redraw when something arrives.
@MainActor
final class MediaPreviewCache {
    static let shared = MediaPreviewCache()

    var onChange: (() -> Void)?

    private var thumbnails: [String: NSImage] = [:]
    private var pendingThumbnails: Set<String> = []
    private var peaks: [String: [Float]] = [:]
    private var pendingPeaks: Set<String> = []

    func thumbnail(
        assetID: AssetID,
        url: URL,
        at seconds: Double
    ) -> NSImage? {
        if StillAssetSupport.isImage(url) {
            let key = "image-\(assetID)"
            if let cached = thumbnails[key] {
                return cached
            }
            if pendingThumbnails.contains(key) {
                return nil
            }
            pendingThumbnails.insert(key)
            Task { [weak self] in
                let image = NSImage(contentsOf: url)
                guard let self else { return }
                self.pendingThumbnails.remove(key)
                self.thumbnails[key] = image
                self.onChange?()
            }
            return nil
        }
        let bucket = Int((seconds * 2).rounded(.down))
        let key = "\(assetID)-\(bucket)"
        if let image = thumbnails[key] {
            return image
        }
        guard !pendingThumbnails.contains(key) else { return nil }
        pendingThumbnails.insert(key)
        let time = CMTime(seconds: Double(bucket) / 2, preferredTimescale: 600)
        Task { [weak self] in
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.maximumSize = CGSize(width: 320, height: 180)
            defer { self?.pendingThumbnails.remove(key) }
            guard
                let result = try? await generator.image(at: time),
                let self
            else {
                return
            }
            let image = NSImage(
                cgImage: result.image,
                size: NSSize(width: result.image.width, height: result.image.height)
            )
            self.thumbnails[key] = image
            if self.thumbnails.count > 240 {
                self.thumbnails.removeAll()
            }
            self.onChange?()
        }
        return nil
    }

    /// RMS envelope at 50 samples per second, enough for the timeline.
    func audioPeaks(assetID: AssetID, url: URL) -> [Float]? {
        if StillAssetSupport.isImage(url) {
            return []
        }
        let key = assetID.description
        if let cached = peaks[key] {
            return cached
        }
        guard !pendingPeaks.contains(key) else { return nil }
        pendingPeaks.insert(key)
        Task { [weak self] in
            let envelope = await Self.extractPeaks(url: url)
            guard let self else { return }
            self.pendingPeaks.remove(key)
            guard !envelope.isEmpty else { return }
            self.peaks[key] = envelope
            self.onChange?()
        }
        return nil
    }

    nonisolated private static func extractPeaks(url: URL) async -> [Float] {
        do {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
                return []
            }
            let duration = try await asset.load(.duration)
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(
                track: track,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMIsFloatKey: true,
                    AVLinearPCMBitDepthKey: 32,
                    AVLinearPCMIsNonInterleaved: false,
                    AVLinearPCMIsBigEndianKey: false
                ]
            )
            guard reader.canAdd(output) else { return [] }
            reader.add(output)
            guard reader.startReading() else { return [] }

            var samples: [Float] = []
            while let buffer = output.copyNextSampleBuffer() {
                appendSamples(from: buffer, into: &samples)
                if samples.count > 8_000_000 {
                    break
                }
            }
            guard !samples.isEmpty else { return [] }

            let seconds = max(CMTimeGetSeconds(duration), 0.01)
            let buckets = max(Int(seconds * 50), 1)
            let step = max(samples.count / buckets, 1)
            var envelope = [Float](repeating: 0, count: buckets)
            for bucket in 0..<buckets {
                let lower = bucket * step
                let upper = min(lower + step, samples.count)
                guard lower < upper else { continue }
                var peak: Float = 0
                for index in lower..<upper {
                    peak = max(peak, abs(samples[index]))
                }
                envelope[bucket] = min(peak, 1)
            }
            return envelope
        } catch {
            return []
        }
    }

    nonisolated private static func appendSamples(
        from buffer: CMSampleBuffer,
        into samples: inout [Float]
    ) {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
        var length = 0
        var pointer: UnsafeMutablePointer<Int8>?
        guard
            CMBlockBufferGetDataPointer(
                block,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &length,
                dataPointerOut: &pointer
            ) == kCMBlockBufferNoErr,
            let pointer
        else {
            return
        }
        let count = length / MemoryLayout<Float>.size
        let floats = UnsafeRawPointer(pointer)
            .bindMemory(to: Float.self, capacity: count)
        samples.append(contentsOf: UnsafeBufferPointer(start: floats, count: count))
    }
}
