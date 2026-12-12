import Accelerate
import AVFoundation
import EditTools
import Foundation
import TimelineCore

public enum BeatAnalyzerError: Error, Equatable, Sendable {
    case unreadableAudio(URL)
    case noAudioTrack(URL)
    case audioTooShort
    case analysisFailed
}

/// Beat detection on decoded audio: spectral flux onsets, a direct tempo and
/// phase search, then a beat grid.
///
/// Everything runs locally with Accelerate and the result is deterministic for
/// the same file. That is what lets the agent score candidates without a model
/// and without a network round trip.
public struct BeatAnalyzer: Sendable {
    public let sampleRate: Double
    public let hopSize: Int
    public let windowSize: Int

    public init(
        sampleRate: Double = 22050,
        hopSize: Int = 512,
        windowSize: Int = 1024
    ) {
        self.sampleRate = sampleRate
        self.hopSize = hopSize
        self.windowSize = windowSize
    }

    public func analyze(url: URL) async throws -> BeatGrid {
        let samples = try await Self.decodeMono(url: url, sampleRate: sampleRate)
        let durationSeconds = Double(samples.count) / sampleRate
        guard durationSeconds >= 2 else {
            throw BeatAnalyzerError.audioTooShort
        }
        let envelope = Self.onsetEnvelope(
            samples: samples,
            hopSize: hopSize,
            windowSize: windowSize
        )
        let frameRate = sampleRate / Double(hopSize)
        guard let tempo = BeatGridBuilder.estimateTempo(
            envelope: envelope,
            frameRate: frameRate
        ) else {
            throw BeatAnalyzerError.analysisFailed
        }
        return try BeatGridBuilder.grid(
            envelope: envelope,
            frameRate: frameRate,
            tempo: tempo,
            hopSize: hopSize,
            windowSize: windowSize
        )
    }

    // MARK: - Decoding

    static func decodeMono(
        url: URL,
        sampleRate: Double
    ) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw BeatAnalyzerError.unreadableAudio(url)
        }
        guard let track = tracks.first else {
            throw BeatAnalyzerError.noAudioTrack(url)
        }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw BeatAnalyzerError.unreadableAudio(url)
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: sampleRate
        ]
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: settings
        )
        guard reader.canAdd(output) else {
            throw BeatAnalyzerError.unreadableAudio(url)
        }
        reader.add(output)
        guard reader.startReading() else {
            throw BeatAnalyzerError.unreadableAudio(url)
        }
        let samples = try readSamples(output: output, url: url)
        guard reader.status != .failed else {
            throw BeatAnalyzerError.unreadableAudio(url)
        }
        return samples
    }

    private static func readSamples(
        output: AVAssetReaderTrackOutput,
        url: URL
    ) throws -> [Float] {
        var samples: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else {
                continue
            }
            let length = CMBlockBufferGetDataLength(block)
            let count = length / MemoryLayout<Float>.size
            guard count > 0 else { continue }
            var chunk = [Float](repeating: 0, count: count)
            let status = chunk.withUnsafeMutableBytes { raw -> OSStatus in
                guard let base = raw.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(
                    block,
                    atOffset: 0,
                    dataLength: length,
                    destination: base
                )
            }
            guard status == kCMBlockBufferNoErr else {
                throw BeatAnalyzerError.unreadableAudio(url)
            }
            samples.append(contentsOf: chunk)
        }
        return samples
    }

    // MARK: - Onsets

    static func onsetEnvelope(
        samples: [Float],
        hopSize: Int,
        windowSize: Int
    ) -> [Float] {
        guard samples.count >= windowSize,
              windowSize >= 32,
              hopSize > 0,
              windowSize.isMultiple(of: 2) else {
            return []
        }
        let half = windowSize / 2
        let frameCount = (samples.count - windowSize) / hopSize + 1
        guard frameCount > 0,
              let dft = vDSP_DFT_zop_CreateSetup(
                  nil,
                  vDSP_Length(windowSize),
                  .FORWARD
              ) else {
            return []
        }
        defer { vDSP_DFT_DestroySetup(dft) }

        var window = [Float](repeating: 0, count: windowSize)
        vDSP_hann_window(&window, vDSP_Length(windowSize), Int32(vDSP_HANN_NORM))

        var previous = [Float](repeating: 0, count: half)
        var envelope = [Float](repeating: 0, count: frameCount)
        var frame = [Float](repeating: 0, count: windowSize)
        var imagInput = [Float](repeating: 0, count: windowSize)
        var realOut = [Float](repeating: 0, count: windowSize)
        var imagOut = [Float](repeating: 0, count: windowSize)

        for index in 0..<frameCount {
            let offset = index * hopSize
            samples.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return }
                vDSP_vmul(base + offset, 1, window, 1, &frame, 1, vDSP_Length(windowSize))
            }
            executeForwardDFT(
                dft,
                real: &frame,
                imag: &imagInput,
                outReal: &realOut,
                outImag: &imagOut
            )
            envelope[index] = flux(
                real: realOut,
                imaginary: imagOut,
                previous: &previous,
                half: half
            )
        }
        return normalizeEnvelope(envelope)
    }

    private static func flux(
        real: [Float],
        imaginary: [Float],
        previous: inout [Float],
        half: Int
    ) -> Float {
        var flux: Float = 0
        for bin in 1..<half {
            let magnitude = (real[bin] * real[bin]
                + imaginary[bin] * imaginary[bin]).squareRoot()
            let difference = magnitude - previous[bin]
            if difference > 0 {
                flux += difference
            }
            previous[bin] = magnitude
        }
        return flux
    }

    private static func executeForwardDFT(
        _ setup: vDSP_DFT_Setup,
        real: inout [Float],
        imag: inout [Float],
        outReal: inout [Float],
        outImag: inout [Float]
    ) {
        real.withUnsafeBufferPointer { inputReal in
            imag.withUnsafeBufferPointer { inputImag in
                outReal.withUnsafeMutableBufferPointer { outputReal in
                    outImag.withUnsafeMutableBufferPointer { outputImag in
                        guard let realBase = inputReal.baseAddress,
                              let imagBase = inputImag.baseAddress,
                              let resultReal = outputReal.baseAddress,
                              let resultImag = outputImag.baseAddress else {
                            return
                        }
                        vDSP_DFT_Execute(
                            setup,
                            realBase,
                            imagBase,
                            resultReal,
                            resultImag
                        )
                    }
                }
            }
        }
    }

    static func normalizeEnvelope(_ envelope: [Float]) -> [Float] {
        guard !envelope.isEmpty else { return [] }
        let radius = 8
        var adjusted = [Float](repeating: 0, count: envelope.count)
        for index in envelope.indices {
            let lower = max(0, index - radius)
            let upper = min(envelope.count - 1, index + radius)
            var sum: Float = 0
            for neighbor in lower...upper {
                sum += envelope[neighbor]
            }
            let mean = sum / Float(upper - lower + 1)
            adjusted[index] = max(0, envelope[index] - mean)
        }
        guard let peak = adjusted.max(), peak > 0 else { return [] }
        for index in adjusted.indices {
            adjusted[index] /= peak
        }
        return adjusted
    }
}
