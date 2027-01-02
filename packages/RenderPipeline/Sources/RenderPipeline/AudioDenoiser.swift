// swiftlint:disable file_length function_body_length cyclomatic_complexity
@preconcurrency import AVFoundation
import Accelerate
import CoreMedia
import Foundation

// MARK: - Configuration types

/// PCM container format written by the file-based denoiser.
public enum AudioDenoiseOutputFormat: String, Sendable, Codable, Hashable, CaseIterable {
    /// 16-bit signed integer little-endian PCM (WAV by default).
    case pcm16
    /// 32-bit float little-endian PCM (WAV by default).
    case float32
}

/// Where the noise power spectrum used for suppression came from.
public enum AudioNoiseProfileSource: String, Sendable, Codable, Hashable {
    case estimated
    case provided
}

/// Tuning for `AudioDenoiser`.
public struct AudioDenoiseOptions: Sendable, Equatable, Hashable, Codable {
    /// Suppression strength in `0...1`. `0` is a bit-identical bypass; `1`
    /// applies the full over-subtraction and the configured attenuation floor.
    public var strength: Float
    /// FFT frame size. Must be a power of two in `256...8192`. The hop is a
    /// quarter of the frame (75% overlap).
    public var frameSize: Int
    /// Maximum attenuation at `strength == 1`, in dB. Scaled linearly by
    /// `strength`, so the effective floor is `maximumReductionDB * strength`.
    public var maximumReductionDB: Float
    /// Fraction of the quietest full frames used to estimate the noise power
    /// spectrum when `noiseProfile` is `nil`. Range `(0, 1]`.
    public var noiseProfilePercentile: Float
    /// Optional noise power spectrum (length `frameSize / 2 + 1`, linear
    /// power per FFT bin, same scaling as `estimateNoiseProfile`). Applied to
    /// every channel; when set, automatic estimation is skipped.
    public var noiseProfile: [Float]?
    /// Format used when a file output URL is written.
    public var outputFormat: AudioDenoiseOutputFormat

    public init(
        strength: Float = 0.8,
        frameSize: Int = 2048,
        maximumReductionDB: Float = 30,
        noiseProfilePercentile: Float = 0.1,
        noiseProfile: [Float]? = nil,
        outputFormat: AudioDenoiseOutputFormat = .pcm16
    ) {
        self.strength = strength
        self.frameSize = frameSize
        self.maximumReductionDB = maximumReductionDB
        self.noiseProfilePercentile = noiseProfilePercentile
        self.noiseProfile = noiseProfile
        self.outputFormat = outputFormat
    }
}

/// Measurements collected while denoising.
public struct AudioDenoiseReport: Sendable, Equatable, Hashable {
    public let sampleRate: Double
    public let channelCount: Int
    /// Sample frames per channel.
    public let frameCount: Int
    public let durationSeconds: Double
    public let strength: Float
    public let fftSize: Int
    public let hopSize: Int
    public let outputFormat: AudioDenoiseOutputFormat
    /// `.estimated` when the profile was derived from the quietest frames,
    /// `.provided` when `options.noiseProfile` was used.
    public let noiseProfileSource: AudioNoiseProfileSource
    /// Number of quiet frames averaged into the estimated profile; `0` when a
    /// profile was provided or the input was fully bypassed.
    public let noiseProfileFrames: Int
    /// Input RMS over all channels in dBFS; `-infinity` for digital silence.
    public let inputRMSDBFS: Double
    /// Output RMS over all channels in dBFS; `-infinity` for digital silence.
    public let outputRMSDBFS: Double
    /// Change in RMS measured on the quietest input frames (windowed), in dB.
    /// Negative means the noise floor was reduced. `nil` when a provided
    /// profile was used or the quiet frames carry no energy.
    public let measuredNoiseReductionDB: Double?
    /// Effective attenuation floor in dB (`maximumReductionDB * strength`).
    public let effectiveMaximumReductionDB: Float

    public init(
        sampleRate: Double,
        channelCount: Int,
        frameCount: Int,
        durationSeconds: Double,
        strength: Float,
        fftSize: Int,
        hopSize: Int,
        outputFormat: AudioDenoiseOutputFormat,
        noiseProfileSource: AudioNoiseProfileSource,
        noiseProfileFrames: Int,
        inputRMSDBFS: Double,
        outputRMSDBFS: Double,
        measuredNoiseReductionDB: Double?,
        effectiveMaximumReductionDB: Float
    ) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.frameCount = frameCount
        self.durationSeconds = durationSeconds
        self.strength = strength
        self.fftSize = fftSize
        self.hopSize = hopSize
        self.outputFormat = outputFormat
        self.noiseProfileSource = noiseProfileSource
        self.noiseProfileFrames = noiseProfileFrames
        self.inputRMSDBFS = inputRMSDBFS
        self.outputRMSDBFS = outputRMSDBFS
        self.measuredNoiseReductionDB = measuredNoiseReductionDB
        self.effectiveMaximumReductionDB = effectiveMaximumReductionDB
    }
}

/// Buffer-level denoise output.
public struct AudioDenoiseBuffer: Sendable, Equatable {
    /// One float array per channel, same length as the input.
    public let channels: [[Float]]
    public let report: AudioDenoiseReport

    public init(channels: [[Float]], report: AudioDenoiseReport) {
        self.channels = channels
        self.report = report
    }
}

/// Failures thrown by `AudioDenoiser`.
public enum AudioDenoiseError: Error, Equatable, Sendable {
    case unreadable(URL)
    case noAudioTrack(URL)
    case emptyAudio
    case unsupportedFormat
    case invalidOptions(String)
    case invalidNoiseProfile(expectedBins: Int, actualBins: Int)
    case unsupportedOutputFormat(URL)
    case analysisFailed
    case writeFailed(URL)
}

// MARK: - Denoiser

/// Offline spectral-gate / Wiener-style speech denoiser.
///
/// The algorithm is a classic short-time spectral attenuation gate:
/// 1. Hann-windowed STFT frames (frame size 2048, hop = frame size / 4).
/// 2. Noise power per bin is estimated from the quietest full frames of the
///    input (or taken from `options.noiseProfile`).
/// 3. Each bin gets a Wiener-style gain with over-subtraction
///    `1 + 3 * strength`, clamped from below by the attenuation floor
///    `-maximumReductionDB * strength` dB.
/// 4. Frames are reconstructed with inverse FFT, synthesis window, and
///    overlap-add normalized by the accumulated squared window.
///
/// This is a lightweight local baseline: it removes stationary broadband
/// noise well and leaves harmonic content mostly intact, but it is not a
/// learned speech enhancer and does not model non-stationary noise.
public enum AudioDenoiser { // swiftlint:disable:this type_body_length
    public static let allowedFrameSizes: ClosedRange<Int> = 256...8192

    // MARK: File-based API

    /// Denoises an audio or video file and writes a PCM WAV/CAF/AIFF file.
    ///
    /// All channels are processed independently at the source sample rate and
    /// channel count. The output directory is created when missing. The
    /// output extension must be one of `wav`, `wave`, `caf`, `aif`, `aiff`.
    ///
    /// - Parameters:
    ///   - input: Audio or video file with an audio track.
    ///   - output: Destination PCM file.
    ///   - options: Denoise tuning and output format.
    /// - Returns: Measurements collected during denoising.
    public static func denoise(
        input: URL,
        output: URL,
        options: AudioDenoiseOptions = AudioDenoiseOptions()
    ) async throws(AudioDenoiseError) -> AudioDenoiseReport {
        try validate(options: options)
        try validateOutputURL(output, format: options.outputFormat)
        let decoded = try await decodeChannels(from: input)
        let result = try denoise(
            samples: decoded.channels,
            sampleRate: decoded.sampleRate,
            options: options
        )
        try write(
            channels: result.channels,
            sampleRate: decoded.sampleRate,
            outputFormat: options.outputFormat,
            to: output
        )
        return result.report
    }

    // MARK: Buffer-based API

    /// Denoises one or more equal-length channels of float PCM in memory.
    ///
    /// - Parameters:
    ///   - samples: One array per channel; all channels must be non-empty and
    ///     have the same length.
    ///   - sampleRate: Sample rate in Hz.
    ///   - options: Denoise tuning. `outputFormat` only affects the report.
    /// - Returns: Processed channels plus measurements.
    public static func denoise(
        samples: [[Float]],
        sampleRate: Double,
        options: AudioDenoiseOptions = AudioDenoiseOptions()
    ) throws(AudioDenoiseError) -> AudioDenoiseBuffer {
        try validate(options: options)
        try validate(sampleRate: sampleRate)
        guard let first = samples.first, !first.isEmpty else { throw .emptyAudio }
        guard samples.allSatisfy({ $0.count == first.count }) else {
            throw .invalidOptions("all channels must contain the same number of frames")
        }
        let providedProfile = try validatedProfile(options: options)
        let fft = try FrameFFT(frameSize: options.frameSize)
        let frameCount = first.count
        let channelCount = samples.count
        var channels: [[Float]] = []
        channels.reserveCapacity(channelCount)
        var inputEnergy = 0.0
        var outputEnergy = 0.0
        var quietInputEnergy = 0.0
        var quietOutputEnergy = 0.0
        var quietFrames = 0
        for channel in samples {
            let outcome = denoiseChannel(
                input: channel,
                options: options,
                providedProfile: providedProfile,
                fft: fft
            )
            channels.append(outcome.samples)
            inputEnergy += signalEnergy(channel)
            outputEnergy += signalEnergy(outcome.samples)
            quietInputEnergy += outcome.quietInputEnergy
            quietOutputEnergy += outcome.quietOutputEnergy
            quietFrames = outcome.quietFrameCount
        }
        let measuredReduction: Double?
        if quietInputEnergy > 1e-12 {
            measuredReduction = 10 * log10(max(quietOutputEnergy, 1e-30) / quietInputEnergy)
        } else {
            measuredReduction = nil
        }
        let totalSamples = Double(frameCount * channelCount)
        let report = AudioDenoiseReport(
            sampleRate: sampleRate,
            channelCount: channelCount,
            frameCount: frameCount,
            durationSeconds: Double(frameCount) / sampleRate,
            strength: options.strength,
            fftSize: options.frameSize,
            hopSize: options.frameSize / 4,
            outputFormat: options.outputFormat,
            noiseProfileSource: providedProfile == nil ? .estimated : .provided,
            noiseProfileFrames: providedProfile == nil ? quietFrames : 0,
            inputRMSDBFS: rmsDBFS(energy: inputEnergy, sampleCount: totalSamples),
            outputRMSDBFS: rmsDBFS(energy: outputEnergy, sampleCount: totalSamples),
            measuredNoiseReductionDB: measuredReduction,
            effectiveMaximumReductionDB: options.maximumReductionDB * options.strength
        )
        return AudioDenoiseBuffer(channels: channels, report: report)
    }

    // MARK: Noise profile

    /// Estimates the linear noise power spectrum from the quietest frames.
    ///
    /// The returned array has `frameSize / 2 + 1` bins and the same scaling
    /// the denoiser expects in `AudioDenoiseOptions.noiseProfile`. Frames are
    /// selected by windowed time-domain energy; ties are broken by frame
    /// index so the result is deterministic. `options.noiseProfile` is ignored.
    public static func estimateNoiseProfile(
        samples: [Float],
        sampleRate: Double,
        options: AudioDenoiseOptions = AudioDenoiseOptions()
    ) throws(AudioDenoiseError) -> [Float] {
        try validate(options: options)
        try validate(sampleRate: sampleRate)
        guard !samples.isEmpty else { throw .emptyAudio }
        let fft = try FrameFFT(frameSize: options.frameSize)
        return estimateProfile(samples: samples, fft: fft, options: options)
    }

    // MARK: Channel core

    private struct ChannelOutcome {
        let samples: [Float]
        let quietInputEnergy: Double
        let quietOutputEnergy: Double
        let quietFrameCount: Int
    }

    private static func denoiseChannel(
        input: [Float],
        options: AudioDenoiseOptions,
        providedProfile: [Float]?,
        fft: FrameFFT
    ) -> ChannelOutcome {
        let frameSize = options.frameSize
        let hop = frameSize / 4
        let starts = quietFrameStarts(
            samples: input,
            frameSize: frameSize,
            hop: hop,
            percentile: options.noiseProfilePercentile,
            window: fft.window
        )
        let quietInputEnergy = starts.reduce(0.0) { partial, start in
            partial + windowedEnergy(input, start: start, window: fft.window)
        }
        let profile = providedProfile ?? estimateProfile(samples: input, fft: fft, options: options)
        guard options.strength > 0 else {
            return ChannelOutcome(
                samples: input,
                quietInputEnergy: quietInputEnergy,
                quietOutputEnergy: quietInputEnergy,
                quietFrameCount: starts.count
            )
        }
        let oversubtraction = 1 + 3 * options.strength
        let effectiveReduction = Double(options.maximumReductionDB) * Double(options.strength)
        let floorGain = Float(pow(10.0, -effectiveReduction / 20.0))
        let pad = frameSize
        let paddedLength = input.count + 2 * pad
        var accumulator = [Float](repeating: 0, count: paddedLength)
        var normalization = [Float](repeating: 0, count: paddedLength)
        let paddedFrameCount = (paddedLength + hop - 1) / hop
        for frameIndex in 0..<paddedFrameCount {
            let start = frameIndex * hop
            let filtered = fft.denoisedFrame(
                samples: input,
                start: start,
                shift: pad,
                profile: profile,
                oversubtraction: oversubtraction,
                floorGain: floorGain
            )
            for index in 0..<frameSize {
                let paddedIndex = start + index
                if paddedIndex >= paddedLength { break }
                let windowValue = fft.window[index]
                accumulator[paddedIndex] += filtered[index] * windowValue
                normalization[paddedIndex] += windowValue * windowValue
            }
        }
        var output = [Float](repeating: 0, count: input.count)
        for index in 0..<input.count {
            let paddedIndex = pad + index
            let norm = normalization[paddedIndex]
            output[index] = norm > 1e-6 ? accumulator[paddedIndex] / norm : input[index]
        }
        let quietOutputEnergy = starts.reduce(0.0) { partial, start in
            partial + windowedEnergy(output, start: start, window: fft.window)
        }
        return ChannelOutcome(
            samples: output,
            quietInputEnergy: quietInputEnergy,
            quietOutputEnergy: quietOutputEnergy,
            quietFrameCount: starts.count
        )
    }

    private static func estimateProfile(
        samples: [Float],
        fft: FrameFFT,
        options: AudioDenoiseOptions
    ) -> [Float] {
        let frameSize = options.frameSize
        let hop = frameSize / 4
        let starts = quietFrameStarts(
            samples: samples,
            frameSize: frameSize,
            hop: hop,
            percentile: options.noiseProfilePercentile,
            window: fft.window
        )
        let bins = frameSize / 2 + 1
        var accumulated = [Double](repeating: 0, count: bins)
        for start in starts {
            let power = fft.powerSpectrum(samples: samples, start: start, shift: 0)
            for bin in 0..<bins {
                accumulated[bin] += Double(power[bin])
            }
        }
        let divisor = Double(max(starts.count, 1))
        return accumulated.map { Float(max($0 / divisor, 1e-12)) }
    }

    /// Deterministic selection of the quietest full frames, returned in
    /// ascending start order so profile accumulation is reproducible.
    private static func quietFrameStarts(
        samples: [Float],
        frameSize: Int,
        hop: Int,
        percentile: Float,
        window: [Float]
    ) -> [Int] {
        let count = samples.count
        let fullFrameCount = count >= frameSize ? (count - frameSize) / hop + 1 : 1
        let requested = Int((Float(fullFrameCount) * percentile).rounded(.up))
        let quietCount = max(1, min(fullFrameCount, requested))
        var energies: [(start: Int, energy: Double)] = []
        energies.reserveCapacity(fullFrameCount)
        for frameIndex in 0..<fullFrameCount {
            let start = frameIndex * hop
            energies.append((start, windowedEnergy(samples, start: start, window: window)))
        }
        let sorted = energies.sorted { lhs, rhs in
            if lhs.energy != rhs.energy { return lhs.energy < rhs.energy }
            return lhs.start < rhs.start
        }
        return sorted.prefix(quietCount).map(\.start).sorted()
    }

    private static func windowedEnergy(_ samples: [Float], start: Int, window: [Float]) -> Double {
        let count = samples.count
        var energy = 0.0
        for index in 0..<window.count {
            let sourceIndex = start + index
            if sourceIndex >= count { break }
            let value = Double(samples[sourceIndex] * window[index])
            energy += value * value
        }
        return energy
    }

    // MARK: Validation

    private static func validate(options: AudioDenoiseOptions) throws(AudioDenoiseError) {
        guard options.strength.isFinite, options.strength >= 0, options.strength <= 1 else {
            throw .invalidOptions("strength must be within 0...1")
        }
        guard allowedFrameSizes.contains(options.frameSize),
              options.frameSize.nonzeroBitCount == 1
        else {
            throw .invalidOptions("frameSize must be a power of two within 256...8192")
        }
        guard options.maximumReductionDB.isFinite,
              options.maximumReductionDB >= 0,
              options.maximumReductionDB <= 120
        else {
            throw .invalidOptions("maximumReductionDB must be within 0...120")
        }
        guard options.noiseProfilePercentile.isFinite,
              options.noiseProfilePercentile > 0,
              options.noiseProfilePercentile <= 1
        else {
            throw .invalidOptions("noiseProfilePercentile must be within (0, 1]")
        }
    }

    private static func validate(sampleRate: Double) throws(AudioDenoiseError) {
        guard sampleRate.isFinite, sampleRate > 0 else {
            throw .invalidOptions("sampleRate must be finite and positive")
        }
    }

    private static func validatedProfile(options: AudioDenoiseOptions) throws(AudioDenoiseError) -> [Float]? {
        guard let profile = options.noiseProfile else { return nil }
        let expected = options.frameSize / 2 + 1
        guard profile.count == expected else {
            throw .invalidNoiseProfile(expectedBins: expected, actualBins: profile.count)
        }
        guard profile.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw .invalidOptions("noiseProfile values must be finite and non-negative")
        }
        return profile
    }

    private static func validateOutputURL(_ url: URL, format: AudioDenoiseOutputFormat) throws(AudioDenoiseError) {
        let allowed: Set<String> = ["wav", "wave", "caf", "aif", "aiff"]
        guard allowed.contains(url.pathExtension.lowercased()) else {
            throw .unsupportedOutputFormat(url)
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            throw .writeFailed(url)
        }
    }

    // MARK: Energy helpers

    private static func signalEnergy(_ samples: [Float]) -> Double {
        var energy = 0.0
        for value in samples {
            let double = Double(value)
            energy += double * double
        }
        return energy
    }

    private static func rmsDBFS(energy: Double, sampleCount: Double) -> Double {
        guard energy > 0, sampleCount > 0 else { return -Double.infinity }
        return 10 * log10(energy / sampleCount)
    }

    // MARK: Decoding

    private struct DecodedPCM {
        let sampleRate: Double
        let channels: [[Float]]
    }

    private static func decodeChannels(from url: URL) async throws(AudioDenoiseError) -> DecodedPCM {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue
        else {
            throw .unreadable(url)
        }
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw .unreadable(url)
        }
        guard let track = tracks.first else {
            throw .noAudioTrack(url)
        }
        let descriptions: [CMFormatDescription]
        do {
            descriptions = try await track.load(.formatDescriptions)
        } catch {
            throw .unreadable(url)
        }
        guard let description = descriptions.first,
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)
        else {
            throw .unsupportedFormat
        }
        let sampleRate = basic.pointee.mSampleRate
        let channelCount = Int(basic.pointee.mChannelsPerFrame)
        guard sampleRate.isFinite, sampleRate > 0, channelCount > 0 else {
            throw .unsupportedFormat
        }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw .unreadable(url)
        }
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
        )
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw .unsupportedFormat }
        reader.add(output)
        guard reader.startReading() else { throw .unreadable(url) }

        var channels = [[Float]](repeating: [], count: channelCount)
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                block,
                atOffset: 0,
                lengthAtOffsetOut: nil,
                totalLengthOut: &length,
                dataPointerOut: &pointer
            )
            guard status == kCMBlockBufferNoErr, let pointer else { continue }
            let floatCount = length / MemoryLayout<Float>.size
            let frames = floatCount / channelCount
            guard frames > 0 else { continue }
            pointer.withMemoryRebound(to: Float.self, capacity: floatCount) { floats in
                for frame in 0..<frames {
                    let base = frame * channelCount
                    for channel in 0..<channelCount {
                        channels[channel].append(floats[base + channel])
                    }
                }
            }
        }
        if reader.status == .failed { throw .unreadable(url) }
        guard let frameCount = channels.first?.count, frameCount > 0 else {
            throw .emptyAudio
        }
        return DecodedPCM(sampleRate: sampleRate, channels: channels)
    }

    // MARK: Writing

    private static func write(
        channels: [[Float]],
        sampleRate: Double,
        outputFormat: AudioDenoiseOutputFormat,
        to url: URL
    ) throws(AudioDenoiseError) {
        let channelCount = channels.count
        guard let frameCount = channels.first?.count, frameCount > 0, channelCount > 0 else {
            throw .emptyAudio
        }
        do {
            let directory = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            var settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channelCount,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            switch outputFormat {
            case .pcm16:
                settings[AVLinearPCMBitDepthKey] = 16
                settings[AVLinearPCMIsFloatKey] = false
            case .float32:
                settings[AVLinearPCMBitDepthKey] = 32
                settings[AVLinearPCMIsFloatKey] = true
            }
            let file = try AVAudioFile(forWriting: url, settings: settings)
            let processingFormat = file.processingFormat
            let processingChannels = Int(processingFormat.channelCount)
            let chunkCapacity: AVAudioFrameCount = 65_536
            var offset = 0
            var remaining = frameCount
            while remaining > 0 {
                let chunk = min(remaining, Int(chunkCapacity))
                guard let buffer = AVAudioPCMBuffer(
                    pcmFormat: processingFormat,
                    frameCapacity: AVAudioFrameCount(chunk)
                ) else {
                    throw AudioDenoiseError.writeFailed(url)
                }
                buffer.frameLength = AVAudioFrameCount(chunk)
                guard let channelData = buffer.floatChannelData else {
                    throw AudioDenoiseError.writeFailed(url)
                }
                for channel in 0..<processingChannels {
                    let source = channels[min(channel, channelCount - 1)]
                    source.withUnsafeBufferPointer { sourceBuffer in
                        guard let base = sourceBuffer.baseAddress else { return }
                        channelData[channel].update(from: base + offset, count: chunk)
                    }
                }
                try file.write(from: buffer)
                offset += chunk
                remaining -= chunk
            }
        } catch let error as AudioDenoiseError {
            throw error
        } catch {
            throw .writeFailed(url)
        }
    }
}

// MARK: - FFT frame processor

/// Reusable vDSP real-FFT workspace for one frame size. Owns the FFTSetup and
/// scratch buffers; methods are not thread-safe and are used sequentially.
private final class FrameFFT {
    let frameSize: Int
    let window: [Float]
    private let halfSize: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private var real: [Float]
    private var imag: [Float]
    private var frame: [Float]

    init(frameSize: Int) throws(AudioDenoiseError) {
        let log2Value = vDSP_Length(frameSize.trailingZeroBitCount)
        guard let created = vDSP_create_fftsetup(log2Value, FFTRadix(kFFTRadix2)) else {
            throw .analysisFailed
        }
        self.setup = created
        self.frameSize = frameSize
        self.halfSize = frameSize / 2
        self.log2n = log2Value
        var hann = [Float](repeating: 0, count: frameSize)
        for index in 0..<frameSize {
            let phase = 2.0 * Double.pi * Double(index) / Double(frameSize)
            hann[index] = Float(0.5 - 0.5 * cos(phase))
        }
        self.window = hann
        self.real = [Float](repeating: 0, count: frameSize / 2)
        self.imag = [Float](repeating: 0, count: frameSize / 2)
        self.frame = [Float](repeating: 0, count: frameSize)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// Windowed power spectrum for estimation (`bins = frameSize / 2 + 1`).
    func powerSpectrum(samples: [Float], start: Int, shift: Int) -> [Float] {
        loadFrame(samples: samples, start: start, shift: shift)
        transformForward()
        var power = [Float](repeating: 0, count: halfSize + 1)
        power[0] = real[0] * real[0]
        power[halfSize] = imag[0] * imag[0]
        for bin in 1..<halfSize {
            power[bin] = real[bin] * real[bin] + imag[bin] * imag[bin]
        }
        return power
    }

    /// Single-forward-FFT spectral gate frame: analysis window, gain, inverse.
    /// Returns the windowed filtered frame (`frameSize` samples) ready for
    /// overlap-add.
    func denoisedFrame( // swiftlint:disable:this function_parameter_count
        samples: [Float],
        start: Int,
        shift: Int,
        profile: [Float],
        oversubtraction: Float,
        floorGain: Float
    ) -> [Float] {
        loadFrame(samples: samples, start: start, shift: shift)
        transformForward()
        let signalFloor: Float = 1e-20
        real[0] *= Self.gain(
            power: real[0] * real[0],
            noise: profile[0],
            oversubtraction: oversubtraction,
            floorGain: floorGain,
            signalFloor: signalFloor
        )
        imag[0] *= Self.gain(
            power: imag[0] * imag[0],
            noise: profile[halfSize],
            oversubtraction: oversubtraction,
            floorGain: floorGain,
            signalFloor: signalFloor
        )
        for bin in 1..<halfSize {
            let power = real[bin] * real[bin] + imag[bin] * imag[bin]
            let binGain = Self.gain(
                power: power,
                noise: profile[bin],
                oversubtraction: oversubtraction,
                floorGain: floorGain,
                signalFloor: signalFloor
            )
            real[bin] *= binGain
            imag[bin] *= binGain
        }
        transformInverse()
        let scale = 1.0 / Float(2 * frameSize)
        var output = [Float](repeating: 0, count: frameSize)
        for bin in 0..<halfSize {
            output[2 * bin] = real[bin] * scale
            output[2 * bin + 1] = imag[bin] * scale
        }
        return output
    }

    private static func gain(
        power: Float,
        noise: Float,
        oversubtraction: Float,
        floorGain: Float,
        signalFloor: Float
    ) -> Float {
        let wiener = 1 - oversubtraction * noise / max(power, signalFloor)
        return max(wiener, floorGain)
    }

    /// Loads the frame whose first sample maps to `start - shift` in `samples`;
    /// samples outside the signal are treated as digital silence.
    private func loadFrame(samples: [Float], start: Int, shift: Int) {
        let count = samples.count
        for index in 0..<frameSize {
            let sourceIndex = start + index - shift
            if sourceIndex >= 0, sourceIndex < count {
                frame[index] = samples[sourceIndex] * window[index]
            } else {
                frame[index] = 0
            }
        }
    }

    private func transformForward() {
        for bin in 0..<halfSize {
            real[bin] = frame[2 * bin]
            imag[bin] = frame[2 * bin + 1]
        }
        real.withUnsafeMutableBufferPointer { realBuffer in
            imag.withUnsafeMutableBufferPointer { imagBuffer in
                guard let realBase = realBuffer.baseAddress, let imagBase = imagBuffer.baseAddress else { return }
                var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
            }
        }
    }

    private func transformInverse() {
        real.withUnsafeMutableBufferPointer { realBuffer in
            imag.withUnsafeMutableBufferPointer { imagBuffer in
                guard let realBase = realBuffer.baseAddress, let imagBase = imagBuffer.baseAddress else { return }
                var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_INVERSE))
            }
        }
    }
}
// swiftlint:enable file_length function_body_length cyclomatic_complexity
