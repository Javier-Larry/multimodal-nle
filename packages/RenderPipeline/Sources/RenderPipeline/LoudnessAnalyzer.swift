// swiftlint:disable cyclomatic_complexity file_length function_body_length identifier_name
@preconcurrency import AVFoundation
import CoreMedia
import Foundation
import TimelineCore

public enum LoudnessAnalyzerError: Error, Equatable, Sendable {
    case unreadable(URL)
    case noAudioTrack
    case unsupportedFormat
    case readerFailed
}

/// EBU R128 / ITU-R BS.1770 loudness and peak measurements.
///
/// Loudness is measured with K-weighting, 400 ms gated blocks, and 3 s
/// short-term windows. Peaks are reported both as sample peak and true peak
/// (4x windowed-sinc oversampling), which is what a broadcast-style meter
/// shows and what clipping checks need.
public struct LoudnessReport: Sendable, Equatable, Hashable {
    /// Programme loudness in LUFS; `-infinity` when no 400 ms block passes
    /// the absolute gate.
    public let integratedLoudness: Double
    public let momentaryMax: Double
    public let shortTermMax: Double
    /// EBU Tech 3342 loudness range in LU; nil when fewer than two gated
    /// short-term blocks exist.
    public let loudnessRange: Double?
    /// Maximum inter-sample peak in dBTP.
    public let truePeak: Double
    /// Maximum sample magnitude in dBFS.
    public let samplePeak: Double
    public let sampleRate: Double
    public let channelCount: Int
    public let durationSeconds: Double

    public var integratedIsDefined: Bool { integratedLoudness.isFinite }
    public var truePeakIsDefined: Bool { truePeak.isFinite }

    /// dB delta that brings the programme to `target` LUFS. Positive values
    /// require a real boost stage; the current renderer only attenuates.
    public func gain(toTarget target: Double) -> Double? {
        guard integratedLoudness.isFinite else { return nil }
        return target - integratedLoudness
    }

    /// Linear attenuation gain (<= 1) for reaching `target` LUFS. Returns nil
    /// when the programme is already quieter than the target or undefined,
    /// because boosting needs a real DSP gain stage.
    public func attenuationGain(toTarget target: Double) -> Double? {
        guard integratedLoudness.isFinite else { return nil }
        let delta = target - integratedLoudness
        guard delta <= 0 else { return nil }
        return pow(10, delta / 20)
    }
}

public enum LoudnessAnalyzer {
    /// Measures an audio or video asset. Video files use their audio track.
    public static func analyze(url: URL) async throws -> LoudnessReport {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw LoudnessAnalyzerError.noAudioTrack
        }
        let descriptions = try await track.load(.formatDescriptions)
        guard
            let description = descriptions.first,
            let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)
        else {
            throw LoudnessAnalyzerError.unsupportedFormat
        }
        let sampleRate = basic.pointee.mSampleRate
        let channels = Int(basic.pointee.mChannelsPerFrame)
        guard sampleRate > 0, channels > 0 else {
            throw LoudnessAnalyzerError.unsupportedFormat
        }
        return try await Task.detached(priority: .userInitiated) {
            try decodeAndMeasure(
                url: url,
                sampleRate: sampleRate,
                channelCount: channels
            )
        }.value
    }

    /// Pure measurement core. Each inner array is one channel of float PCM.
    public static func analyze(
        samples: [[Float]],
        sampleRate: Double
    ) -> LoudnessReport {
        let channels = max(samples.count, 1)
        let accumulator = Accumulator(
            sampleRate: sampleRate,
            channelCount: channels
        )
        let frameCount = samples.map(\.count).max() ?? 0
        for frame in 0..<frameCount {
            for channel in 0..<channels {
                let value = frame < samples[channel].count ? samples[channel][frame] : 0
                accumulator.push(value, channel: channel)
            }
        }
        return accumulator.finish()
    }

    private static func decodeAndMeasure(
        url: URL,
        sampleRate: Double,
        channelCount: Int
    ) throws -> LoudnessReport {
        let asset = AVURLAsset(url: url)
        let tracks = asset.tracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw LoudnessAnalyzerError.noAudioTrack
        }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw LoudnessAnalyzerError.readerFailed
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
        guard reader.canAdd(output) else {
            throw LoudnessAnalyzerError.readerFailed
        }
        reader.add(output)
        guard reader.startReading() else {
            throw LoudnessAnalyzerError.unreadable(url)
        }

        let accumulator = Accumulator(
            sampleRate: sampleRate,
            channelCount: channelCount
        )
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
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
                        accumulator.push(floats[base + channel], channel: channel)
                    }
                }
            }
        }
        guard reader.status == .completed else {
            throw LoudnessAnalyzerError.readerFailed
        }
        return accumulator.finish()
    }
}

// MARK: - Measurement

private final class Accumulator {
    private let sampleRate: Double
    private let channelCount: Int
    private let weights: [Double]
    private let subBlockSamples: Int
    private let kFilter: KWeighting

    private var filterStates: [BiquadState]
    private var truePeak: TruePeak
    private var subBlockEnergy: [Double]
    private var subBlockCount = 0
    private var subBlocks: [Double] = []
    private var samplePeak: Double = 0
    private var totalFrames = 0

    init(sampleRate: Double, channelCount: Int) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.weights = Self.channelWeights(channelCount)
        self.subBlockSamples = max(1, Int((sampleRate * 0.1).rounded()))
        self.kFilter = KWeighting(sampleRate: sampleRate)
        self.filterStates = Array(
            repeating: BiquadState(),
            count: channelCount * 2
        )
        self.truePeak = TruePeak(channelCount: channelCount)
        self.subBlockEnergy = Array(repeating: 0, count: channelCount)
    }

    /// BS.1770 channel weights: mono/stereo channels are unity; 5.1 excludes
    /// LFE and boosts surrounds by +1.5 dB.
    private static func channelWeights(_ count: Int) -> [Double] {
        switch count {
        case 6:
            return [1, 1, 1, 0, 1.41, 1.41]
        default:
            return Array(repeating: 1, count: count)
        }
    }

    func push(_ sample: Float, channel: Int) {
        let value = Double(sample)
        samplePeak = max(samplePeak, abs(value))
        truePeak.push(sample, channel: channel)

        let stage1 = kFilter.stage1.process(&filterStates[channel * 2], value)
        let weighted = kFilter.stage2.process(&filterStates[channel * 2 + 1], stage1)
        subBlockEnergy[channel] += weighted * weighted

        if channel == channelCount - 1 {
            totalFrames += 1
            subBlockCount += 1
            if subBlockCount == subBlockSamples {
                finishSubBlock()
            }
        }
    }

    private func finishSubBlock() {
        var energy = 0.0
        for channel in 0..<channelCount {
            energy += weights[channel] * subBlockEnergy[channel] / Double(subBlockCount)
            subBlockEnergy[channel] = 0
        }
        subBlockCount = 0
        subBlocks.append(energy)

    }

    func finish() -> LoudnessReport {
        // A partial final sub-block still matters for short clips; treat it as
        // a full block's worth of energy so the 400 ms gate can open.
        if subBlockCount > 0 {
            var energy = 0.0
            for channel in 0..<channelCount {
                energy += weights[channel]
                    * subBlockEnergy[channel] / Double(subBlockSamples)
            }
            subBlocks.append(energy)
        }
        // Recompute gated blocks from all sub-blocks including a partial tail.
        var allBlocks: [Double] = []
        if subBlocks.count >= 4 {
            for end in 4...subBlocks.count {
                let slice = subBlocks[(end - 4)..<end]
                allBlocks.append(slice.reduce(0, +) / 4)
            }
        }
        var allShortTerm: [Double] = []
        if subBlocks.count >= 30 {
            for end in 30...subBlocks.count {
                let slice = subBlocks[(end - 30)..<end]
                allShortTerm.append(slice.reduce(0, +) / 30)
            }
        }

        let integrated = Self.integrated(allBlocks)
        let lra = Self.loudnessRange(allShortTerm)
        let momentaryMax = allBlocks.map(Self.loudness).max() ?? -.infinity
        let shortTermMax = allShortTerm.map(Self.loudness).max() ?? -.infinity

        return LoudnessReport(
            integratedLoudness: integrated,
            momentaryMax: momentaryMax,
            shortTermMax: shortTermMax,
            loudnessRange: lra,
            truePeak: Self.decibels(truePeak.maxAmplitude),
            samplePeak: Self.decibels(samplePeak),
            sampleRate: sampleRate,
            channelCount: channelCount,
            durationSeconds: Double(totalFrames) / sampleRate
        )
    }

    private static func loudness(_ energy: Double) -> Double {
        guard energy > 0 else { return -.infinity }
        return -0.691 + 10 * log10(energy)
    }

    private static func decibels(_ amplitude: Double) -> Double {
        guard amplitude > 0 else { return -.infinity }
        return 20 * log10(amplitude)
    }

    private static func integrated(_ energies: [Double]) -> Double {
        let absolute = energies.filter { loudness($0) > -70 }
        let meanAbsolute = absolute.reduce(0, +) / Double(max(absolute.count, 1))
        guard !absolute.isEmpty, meanAbsolute > 0 else {
            return -.infinity
        }
        let relativeThreshold = loudness(meanAbsolute) - 10
        let gated = absolute.filter { loudness($0) > relativeThreshold }
        guard !gated.isEmpty else { return -.infinity }
        return loudness(gated.reduce(0, +) / Double(gated.count))
    }

    private static func loudnessRange(_ energies: [Double]) -> Double? {
        let absolute = energies.filter { loudness($0) > -70 }
        guard absolute.count >= 2 else { return nil }
        let meanAbsolute = absolute.reduce(0, +) / Double(absolute.count)
        guard meanAbsolute > 0 else { return nil }
        let relativeThreshold = loudness(meanAbsolute) - 20
        let values = absolute
            .filter { loudness($0) > relativeThreshold }
            .map(loudness)
            .sorted()
        guard values.count >= 2 else { return nil }
        let lower = percentile(values, 0.10)
        let upper = percentile(values, 0.95)
        return max(0, upper - lower)
    }

    private static func percentile(_ sorted: [Double], _ fraction: Double) -> Double {
        guard sorted.count > 1 else { return sorted[0] }
        let position = fraction * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        let mix = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * mix
    }
}

private struct BiquadState {
    var z1 = 0.0
    var z2 = 0.0
}

private struct BiquadCoefficients {
    let b0: Double
    let b1: Double
    let b2: Double
    let a1: Double
    let a2: Double

    func process(_ state: inout BiquadState, _ input: Double) -> Double {
        let output = b0 * input + state.z1
        state.z1 = b1 * input - a1 * output + state.z2
        state.z2 = b2 * input - a2 * output
        return output
    }
}

/// ITU-R BS.1770 K-weighting: a high shelf followed by a high-pass filter.
private struct KWeighting {
    let stage1: BiquadCoefficients
    let stage2: BiquadCoefficients

    init(sampleRate: Double) {
        let fs = sampleRate
        let shelfFrequency = 1681.974450955533
        let shelfGain = 3.999843853973347
        let shelfQ = 0.7071752369554196
        let shelfK = tan(.pi * shelfFrequency / fs)
        let vh = pow(10, shelfGain / 20)
        let vb = pow(vh, 0.4996667741545416)
        let shelfA0 = 1 + shelfK / shelfQ + shelfK * shelfK
        stage1 = BiquadCoefficients(
            b0: (vh + vb * shelfK / shelfQ + shelfK * shelfK) / shelfA0,
            b1: 2 * (shelfK * shelfK - vh) / shelfA0,
            b2: (vh - vb * shelfK / shelfQ + shelfK * shelfK) / shelfA0,
            a1: 2 * (shelfK * shelfK - 1) / shelfA0,
            a2: (1 - shelfK / shelfQ + shelfK * shelfK) / shelfA0
        )

        let highPassFrequency = 38.13547087602444
        let highPassQ = 0.5003270373238773
        let hpK = tan(.pi * highPassFrequency / fs)
        let hpA0 = 1 + hpK / highPassQ + hpK * hpK
        stage2 = BiquadCoefficients(
            b0: 1 / hpA0,
            b1: -2 / hpA0,
            b2: 1 / hpA0,
            a1: 2 * (hpK * hpK - 1) / hpA0,
            a2: (1 - hpK / highPassQ + hpK * hpK) / hpA0
        )
    }
}

/// 4x windowed-sinc true-peak detector. Each new sample evaluates the three
/// intermediate phases between the sample delayed by `tapsPerSide` and its
/// neighbour, which catches inter-sample overs that sample peak misses.
private final class TruePeak {
    static let tapsPerSide = 8
    static let windowLength = 2 * tapsPerSide + 1

    let channelCount: Int
    private var rings: [[Double]]
    private var heads: [Int]
    private var filled: [Int]
    private let phases: [[Double]]
    private(set) var maxAmplitude: Double = 0

    init(channelCount: Int) {
        self.channelCount = channelCount
        let length = Self.windowLength
        rings = Array(repeating: Array(repeating: 0, count: length), count: channelCount)
        heads = Array(repeating: 0, count: channelCount)
        filled = Array(repeating: 0, count: channelCount)
        phases = (1...3).map { phase in
            let fraction = Double(phase) / 4
            var weights = [Double](repeating: 0, count: length)
            var sum = 0.0
            for index in 0..<length {
                let m = Double(index - Self.tapsPerSide) - fraction
                let sinc: Double = abs(m) < 1e-9
                    ? 1
                    : sin(.pi * m) / (.pi * m)
                let normalized = abs(m) / Double(Self.tapsPerSide)
                let window = normalized >= 1
                    ? 0
                    : 0.5 * (1 + cos(.pi * normalized))
                let weight = sinc * window
                weights[index] = weight
                sum += weight
            }
            if sum != 0 {
                weights = weights.map { $0 / sum }
            }
            return weights
        }
    }

    func push(_ sample: Float, channel: Int) {
        let value = Double(sample)
        let length = Self.windowLength
        if filled[channel] < length {
            rings[channel][filled[channel]] = value
            filled[channel] += 1
        } else {
            rings[channel][heads[channel]] = value
            heads[channel] = (heads[channel] + 1) % length
        }
        maxAmplitude = max(maxAmplitude, abs(value))

        guard filled[channel] == length else { return }
        // Chronological order: index 0 is the oldest sample.
        var window = [Double](repeating: 0, count: length)
        for offset in 0..<length {
            window[offset] = rings[channel][(heads[channel] + offset) % length]
        }
        for weights in phases {
            var interpolated = 0.0
            for offset in 0..<length {
                interpolated += window[offset] * weights[offset]
            }
            maxAmplitude = max(maxAmplitude, abs(interpolated))
        }
    }
}

extension LoudnessAnalyzer {
    /// Measures the mixed audio of a whole timeline without writing a movie.
    /// Returns nil when the plan has no audio segments.
    @MainActor
    public static func analyze(
        plan: CompositionPlan,
        assets: [AssetID: URL]
    ) async throws -> LoudnessReport? {
        let build = try await AVCompositionBuilder().makeBuild(
            plan: plan,
            assets: assets
        )
        guard !build.audioTracks.isEmpty else {
            return nil
        }
        let trackIDs = Set(build.audioTracks.map(\.trackID))
        let tracks = build.composition
            .tracks(withMediaType: .audio)
            .filter { trackIDs.contains($0.trackID) }
        guard !tracks.isEmpty else {
            return nil
        }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: build.composition)
        } catch {
            throw LoudnessAnalyzerError.readerFailed
        }
        let sampleRate = 48_000.0
        let channels = 2
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels
        ]
        let output = AVAssetReaderAudioMixOutput(
            audioTracks: tracks,
            audioSettings: settings
        )
        output.audioMix = AVCompositionBuilder.makeAudioMix(build: build)
        guard reader.canAdd(output) else {
            throw LoudnessAnalyzerError.readerFailed
        }
        reader.add(output)
        guard reader.startReading() else {
            throw LoudnessAnalyzerError.readerFailed
        }
        let accumulator = Accumulator(
            sampleRate: sampleRate,
            channelCount: channels
        )
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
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
            let frames = floatCount / channels
            guard frames > 0 else { continue }
            pointer.withMemoryRebound(to: Float.self, capacity: floatCount) { floats in
                for frame in 0..<frames {
                    let base = frame * channels
                    accumulator.push(floats[base], channel: 0)
                    accumulator.push(floats[base + 1], channel: 1)
                }
            }
        }
        guard reader.status == .completed else {
            throw LoudnessAnalyzerError.readerFailed
        }
        return accumulator.finish()
    }
}

// swiftlint:enable cyclomatic_complexity file_length function_body_length identifier_name
