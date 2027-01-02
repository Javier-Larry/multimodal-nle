// swiftlint:disable file_length
import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

// MARK: - Deterministic signal helpers

/// xorshift64* so every fixture is reproducible without seeding system RNGs.
private struct DeterministicNoise {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    mutating func next() -> Float {
        state ^= state >> 12
        state ^= state << 25
        state ^= state >> 27
        let value = state &* 0x2545_F491_4F6C_DD1D
        let unit = Float((value >> 40) & 0x00FF_FFFF) / Float(0x00FF_FFFF)
        return unit * 2 - 1
    }
}

private let syncRate = AudioSyncAnalyzer.analysisSampleRate

/// Chirp plus broadband noise so the correlation peak is sharp and unique.
private func syncReference(seconds: Double = 2) -> [Float] {
    let count = Int(seconds * syncRate)
    var noise = DeterministicNoise(seed: 0x9E37_79B9_7F4A_7C15)
    var samples = [Float](repeating: 0, count: count)
    for index in 0..<count {
        let time = Double(index) / syncRate
        let chirp = sin(2 * Double.pi * (220 * time + 90 * time * time))
        let envelope = 0.55 + 0.45 * sin(2 * Double.pi * 3.1 * time)
        samples[index] = Float(0.22 * chirp * envelope + 0.12 * Double(noise.next()))
    }
    return samples
}

/// Places `reference` after `delaySeconds` of low-level noise; a zero delay
/// yields an exact copy.
private func targetWithDelay(
    reference: [Float],
    delaySeconds: Double,
    noiseAmplitude: Float = 0
) -> [Float] {
    let delay = Int((delaySeconds * syncRate).rounded())
    var target = [Float](repeating: 0, count: delay + reference.count)
    if noiseAmplitude > 0 {
        var noise = DeterministicNoise(seed: 0xDEAD_BEEF_CAFE_F00D)
        for index in target.indices {
            target[index] = noise.next() * noiseAmplitude
        }
    }
    for index in reference.indices {
        target[delay + index] += reference[index]
    }
    return target
}

private let speechRate = 16_000.0
private let noiseRanges = [320..<7680, 16_320..<23_680]
private let voiceRanges = [8_320..<15_680, 24_320..<31_680]

private func voiceSample(at index: Int) -> Float {
    let time = Double(index) / speechRate
    let fundamental = 160.0
    var value = 0.0
    for harmonic in 1...8 {
        let weight = (1.0 / Double(harmonic)) * (harmonic == 2 || harmonic == 3 ? 1.4 : 1.0)
        value += weight * sin(2 * Double.pi * fundamental * Double(harmonic) * time)
    }
    return Float(value * 0.075)
}

/// Two seconds alternating 0.5 s of noise-only and 0.5 s of voice plus noise.
private func speechMixture() -> [Float] {
    let count = Int(2 * speechRate)
    let half = Int(0.5 * speechRate)
    var noise = DeterministicNoise(seed: 0x1234_5678_9ABC_DEF1)
    var samples = [Float](repeating: 0, count: count)
    for index in 0..<count {
        let noiseSample = noise.next() * 0.02
        let inSpeech = index % (2 * half) >= half
        samples[index] = (inSpeech ? voiceSample(at: index) : 0) + noiseSample
    }
    return samples
}

private func levelDB(_ samples: [Float], ranges: [Range<Int>]) -> Double {
    var energy = 0.0
    var count = 0
    for range in ranges {
        for index in range where index < samples.count {
            energy += Double(samples[index]) * Double(samples[index])
            count += 1
        }
    }
    guard count > 0 else { return -Double.infinity }
    return 10 * log10(max(energy / Double(count), 1e-30))
}

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("audio-intelligence-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func interleavedFloatSettings(sampleRate: Double, channels: Int) -> [String: Any] {
    [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: channels,
        AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsFloatKey: true,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false
    ]
}

private func writeWAV(channels: [[Float]], sampleRate: Double, to url: URL) throws {
    guard let first = channels.first,
          let format = AVAudioFormat(
              standardFormatWithSampleRate: sampleRate,
              channels: AVAudioChannelCount(channels.count)
          ),
          let buffer = AVAudioPCMBuffer(
              pcmFormat: format,
              frameCapacity: AVAudioFrameCount(first.count)
          ),
          let destination = buffer.floatChannelData
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    buffer.frameLength = AVAudioFrameCount(first.count)
    for (channelIndex, channel) in channels.enumerated() {
        channel.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            destination[channelIndex].update(from: base, count: first.count)
        }
    }
    let settings = interleavedFloatSettings(sampleRate: sampleRate, channels: channels.count)
    let file = try AVAudioFile(forWriting: url, settings: settings)
    try file.write(from: buffer)
}

private func readWAV(url: URL) throws -> (sampleRate: Double, channels: [[Float]]) {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    let count = Int(file.length)
    guard let buffer = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: AVAudioFrameCount(count)
    ) else {
        throw CocoaError(.fileReadUnknown)
    }
    try file.read(into: buffer)
    let frames = Int(buffer.frameLength)
    var channels: [[Float]] = []
    if let data = buffer.floatChannelData {
        for channel in 0..<Int(format.channelCount) {
            channels.append(Array(UnsafeBufferPointer(start: data[channel], count: frames)))
        }
    }
    return (format.sampleRate, channels)
}

private func syncFailure(
    _ body: () throws -> AudioSyncResult
) -> AudioSyncError? {
    do {
        _ = try body()
        return nil
    } catch let error as AudioSyncError {
        return error
    } catch {
        Issue.record("unexpected sync error type: \(error)")
        return nil
    }
}

private func denoiseFailure(
    _ body: () throws -> AudioDenoiseBuffer
) -> AudioDenoiseError? {
    do {
        _ = try body()
        return nil
    } catch let error as AudioDenoiseError {
        return error
    } catch {
        Issue.record("unexpected denoise error type: \(error)")
        return nil
    }
}

private func expectInvalidDenoiseOptions(
    _ body: () throws -> AudioDenoiseBuffer,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    guard case .invalidOptions? = denoiseFailure(body) else {
        Issue.record("expected AudioDenoiseError.invalidOptions", sourceLocation: sourceLocation)
        return
    }
}

// MARK: - AudioSync

@Suite("Audio sync analyzer")
struct AudioSyncAnalyzerTests {
    @Test("buffer alignment recovers a positive offset within one sample")
    func positiveOffsetAlignment() throws {
        let reference = syncReference()
        let target = targetWithDelay(reference: reference, delaySeconds: 0.35, noiseAmplitude: 0.02)
        let result = try AudioSyncAnalyzer.align(reference: reference, target: target)
        #expect(abs(result.offsetSeconds - 0.35) < 1e-9)
        #expect(abs(result.offsetSeconds - 0.35) < 1.0 / result.sampleRate)
        #expect(result.confidence > 0.9)
        #expect(result.confidence <= 1)
        #expect(result.sampleRate == syncRate)
        #expect(result.lagSamples == 5_600)
        #expect(result.comparedSamples == reference.count)
        #expect(abs(result.referenceDurationSeconds - 2.0) < 1e-9)
        #expect(abs(result.targetDurationSeconds - 2.35) < 1e-9)
    }

    @Test("buffer alignment recovers a negative offset from a trimmed target")
    func negativeOffsetAlignment() throws {
        let reference = syncReference()
        let target = Array(reference[6_400...])
        let result = try AudioSyncAnalyzer.align(reference: reference, target: target)
        #expect(abs(result.offsetSeconds + 0.4) < 1e-9)
        #expect(result.lagSamples == -6_400)
        #expect(result.comparedSamples == target.count)
        #expect(result.confidence > 0.99)
    }

    @Test("full search finds an offset beyond the default half-window")
    func fullSearchFindsLongOffset() throws {
        let reference = syncReference()
        let target = targetWithDelay(reference: reference, delaySeconds: 1.35, noiseAmplitude: 0.02)
        let result = try AudioSyncAnalyzer.align(reference: reference, target: target)
        #expect(abs(result.offsetSeconds - 1.35) < 1e-9)
        #expect(result.lagSamples == 21_600)
        #expect(result.comparedSamples == reference.count)
        #expect(result.confidence > 0.9)
    }

    @Test("a search range that excludes the true offset reports low confidence")
    func searchRangeExcludesOffset() throws {
        let reference = syncReference()
        let target = targetWithDelay(reference: reference, delaySeconds: 1.2, noiseAmplitude: 0.02)
        let error = syncFailure {
            try AudioSyncAnalyzer.align(reference: reference, target: target, searchRange: 0.5)
        }
        guard case .lowConfidence(let best, let required)? = error else {
            Issue.record("expected lowConfidence, got \(String(describing: error))")
            return
        }
        #expect(best < required)
        #expect(best < 0.5)
        #expect(required == AudioSyncAnalyzer.defaultMinimumConfidence)
    }

    @Test("a shorter target excerpt is aligned against the full reference")
    func shorterTargetExcerpt() throws {
        let reference = syncReference()
        let target = Array(reference[3_200..<19_200])
        let result = try AudioSyncAnalyzer.align(reference: reference, target: target)
        #expect(abs(result.offsetSeconds + 0.2) < 1e-9)
        #expect(result.lagSamples == -3_200)
        #expect(result.comparedSamples == target.count)
        #expect(result.confidence > 0.99)
    }

    @Test("uncorrelated noise is rejected as low confidence")
    func uncorrelatedNoiseIsRejected() {
        var first = DeterministicNoise(seed: 0x1111_2222_3333_4444)
        var second = DeterministicNoise(seed: 0x5555_6666_7777_8888)
        let reference = (0..<16_000).map { _ in first.next() * 0.2 }
        let target = (0..<16_000).map { _ in second.next() * 0.2 }
        let error = syncFailure { try AudioSyncAnalyzer.align(reference: reference, target: target) }
        guard case .lowConfidence(let best, let required)? = error else {
            Issue.record("expected lowConfidence, got \(String(describing: error))")
            return
        }
        #expect(best < required)
        #expect(best < 0.3)
    }

    @Test("silence, empty buffers, and invalid arguments raise typed errors")
    func invalidArgumentsAndSilence() {
        let reference = syncReference()
        let silence = [Float](repeating: 0, count: reference.count)
        #expect(syncFailure { try AudioSyncAnalyzer.align(reference: silence, target: reference) }
            == .silentReference)
        #expect(syncFailure { try AudioSyncAnalyzer.align(reference: reference, target: silence) }
            == .silentTarget)
        #expect(syncFailure { try AudioSyncAnalyzer.align(reference: silence, target: silence) }
            == .silentReference)
        #expect(syncFailure { try AudioSyncAnalyzer.align(reference: [], target: reference) }
            == .emptyReference)
        #expect(syncFailure { try AudioSyncAnalyzer.align(reference: reference, target: []) }
            == .emptyTarget)
        #expect(syncFailure {
            try AudioSyncAnalyzer.align(reference: reference, target: reference, sampleRate: 0)
        } == .invalidSampleRate(0))
        #expect(syncFailure {
            try AudioSyncAnalyzer.align(reference: reference, target: reference, searchRange: -0.1)
        } == .invalidSearchRange(-0.1))
        #expect(syncFailure {
            try AudioSyncAnalyzer.align(
                reference: reference,
                target: reference,
                minimumConfidence: 1.5
            )
        } == .invalidMinimumConfidence(1.5))
    }

    @Test("WAV files are decoded and aligned end to end")
    func fileAlignment() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let reference = syncReference()
        let target = targetWithDelay(reference: reference, delaySeconds: 0.5, noiseAmplitude: 0.02)
        let referenceURL = directory.appendingPathComponent("reference.wav")
        let targetURL = directory.appendingPathComponent("target.wav")
        try writeWAV(channels: [reference], sampleRate: syncRate, to: referenceURL)
        try writeWAV(channels: [target], sampleRate: syncRate, to: targetURL)
        let result = try await AudioSyncAnalyzer.align(reference: referenceURL, target: targetURL)
        #expect(result.sampleRate == syncRate)
        #expect(abs(result.offsetSeconds - 0.5) <= 2.0 / result.sampleRate)
        #expect(result.confidence > 0.9)
        #expect(abs(result.referenceDurationSeconds - 2.0) < 0.01)
        #expect(abs(result.targetDurationSeconds - 2.5) < 0.01)
    }

    @Test("a video container with an audio track aligns like a raw WAV")
    func videoContainerAlignment() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let reference = syncReference()
        let target = targetWithDelay(reference: reference, delaySeconds: 0.25, noiseAmplitude: 0.02)
        let silentVideoURL = directory.appendingPathComponent("silent.mov")
        try await TestMediaFactory.makeVideoWithoutAudio(at: silentVideoURL, duration: 2.5)
        let referenceURL = directory.appendingPathComponent("reference.wav")
        let targetWAV = directory.appendingPathComponent("target.wav")
        let targetVideoURL = directory.appendingPathComponent("target.mov")
        try writeWAV(channels: [reference], sampleRate: syncRate, to: referenceURL)
        try writeWAV(channels: [target], sampleRate: syncRate, to: targetWAV)
        try await TestMediaFactory.combine(video: silentVideoURL, audio: targetWAV, into: targetVideoURL)
        let result = try await AudioSyncAnalyzer.align(reference: referenceURL, target: targetVideoURL)
        #expect(abs(result.offsetSeconds - 0.25) <= 0.02)
        #expect(result.confidence > 0.8)
    }

    @Test("missing files and audio-less videos raise typed sync errors")
    func fileErrors() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = directory.appendingPathComponent("missing.wav")
        do {
            _ = try await AudioSyncAnalyzer.align(reference: missing, target: missing)
            Issue.record("expected unreadable reference")
        } catch {
            #expect(error == .unreadable(missing))
        }
        let videoURL = directory.appendingPathComponent("silent.mov")
        try await TestMediaFactory.makeVideoWithoutAudio(at: videoURL, duration: 0.3)
        do {
            _ = try await AudioSyncAnalyzer.align(reference: videoURL, target: videoURL)
            Issue.record("expected noAudioTrack")
        } catch {
            #expect(error == .noAudioTrack(videoURL))
        }
    }
}

// MARK: - Timecode

@Suite("Audio timecode offset")
struct AudioTimecodeOffsetTests {
    @Test("30 fps integral frame rates stay exact")
    func integralFrameRate() throws {
        let result = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 10, den: 1),
            targetStart: try RationalTime(num: 17, den: 2),
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(result.offset == (try RationalTime(num: 3, den: 2)))
        #expect(result.exactFrames == (try RationalTime(num: 45, den: 1)))
        #expect(result.frames == 45)
        #expect(result.snappedOffset == (try RationalTime(num: 3, den: 2)))
        #expect(result.isFrameAligned)
    }

    @Test("29.97 NTSC rates round to the nearest frame without losing the exact value")
    func ntscFrameRate() throws {
        let result = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 1, den: 1),
            targetStart: try RationalTime(num: 0, den: 1),
            frameRate: try RationalTime(num: 30_000, den: 1_001)
        )
        #expect(result.offset == (try RationalTime(num: 1, den: 1)))
        #expect(result.exactFrames == (try RationalTime(num: 30_000, den: 1_001)))
        #expect(result.frames == 30)
        #expect(result.snappedOffset == (try RationalTime(num: 1_001, den: 1_000)))
        #expect(!result.isFrameAligned)
    }

    @Test("non-integral frame counts and negative offsets round half away from zero")
    func roundingAndNegativeOffsets() throws {
        let fractional = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 101, den: 100),
            targetStart: try RationalTime(num: 0, den: 1),
            frameRate: try RationalTime(num: 24, den: 1)
        )
        #expect(fractional.exactFrames == (try RationalTime(num: 606, den: 25)))
        #expect(fractional.frames == 24)
        #expect(fractional.snappedOffset == (try RationalTime(num: 1, den: 1)))
        #expect(!fractional.isFrameAligned)

        let negative = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 8, den: 1),
            targetStart: try RationalTime(num: 21, den: 2),
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(negative.offset == (try RationalTime(num: -5, den: 2)))
        #expect(negative.exactFrames == (try RationalTime(num: -75, den: 1)))
        #expect(negative.frames == -75)
        #expect(negative.snappedOffset == (try RationalTime(num: -5, den: 2)))
        #expect(negative.isFrameAligned)

        let positiveTie = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 1, den: 60),
            targetStart: try RationalTime(num: 0, den: 1),
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(positiveTie.exactFrames == (try RationalTime(num: 1, den: 2)))
        #expect(positiveTie.frames == 1)
        #expect(positiveTie.snappedOffset == (try RationalTime(num: 1, den: 30)))
        #expect(!positiveTie.isFrameAligned)

        let negativeTie = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 0, den: 1),
            targetStart: try RationalTime(num: 1, den: 60),
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(negativeTie.frames == -1)
        #expect(negativeTie.snappedOffset == (try RationalTime(num: -1, den: 30)))
    }

    @Test("invalid frame rates and overflow throw typed timecode errors")
    func timecodeErrors() throws {
        let zero = try RationalTime(num: 0, den: 1)
        let start = try RationalTime(num: 1, den: 1)
        #expect(throws: AudioTimecodeError.invalidFrameRate) {
            try AudioSyncAnalyzer.timecodeOffset(referenceStart: start, targetStart: zero, frameRate: zero)
        }
        let negativeRate = try RationalTime(num: -30, den: 1)
        #expect(throws: AudioTimecodeError.invalidFrameRate) {
            try AudioSyncAnalyzer.timecodeOffset(
                referenceStart: start,
                targetStart: zero,
                frameRate: negativeRate
            )
        }
        let huge = try RationalTime(num: Int64.max, den: 1)
        #expect(throws: AudioTimecodeError.overflow) {
            try AudioSyncAnalyzer.timecodeOffset(
                referenceStart: huge,
                targetStart: zero,
                frameRate: try RationalTime(num: 30, den: 1)
            )
        }
    }

    @Test("measured offset agrees with frame-snapped timecode difference")
    func syncAndTimecodeAgree() throws {
        let reference = syncReference()
        let target = targetWithDelay(reference: reference, delaySeconds: 0.5, noiseAmplitude: 0.02)
        let sync = try AudioSyncAnalyzer.align(reference: reference, target: target)
        let timecode = try AudioSyncAnalyzer.timecodeOffset(
            referenceStart: try RationalTime(num: 10, den: 1),
            targetStart: try RationalTime(num: 19, den: 2),
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(abs(sync.offsetSeconds - 0.5) < 1e-9)
        #expect(timecode.snappedOffset == (try RationalTime(num: 1, den: 2)))
        #expect(timecode.frames == 15)
        #expect(timecode.isFrameAligned)
    }
}

// MARK: - Denoise

@Suite("Audio denoiser")
struct AudioDenoiserTests {
    @Test("spectral gate lowers the noise floor while preserving voice energy")
    func reducesNoiseAndPreservesVoice() throws {
        let mixture = speechMixture()
        let result = try AudioDenoiser.denoise(samples: [mixture], sampleRate: speechRate)
        let output = result.channels[0]
        let report = result.report
        #expect(output.count == mixture.count)
        #expect(output.allSatisfy { $0.isFinite })
        #expect(report.channelCount == 1)
        #expect(report.frameCount == 32_000)
        #expect(abs(report.durationSeconds - 2.0) < 1e-9)
        #expect(report.fftSize == 2_048)
        #expect(report.hopSize == 512)
        #expect(report.noiseProfileSource == .estimated)
        #expect(report.noiseProfileFrames == 6)

        let inputNoise = levelDB(mixture, ranges: noiseRanges)
        let outputNoise = levelDB(output, ranges: noiseRanges)
        let noiseReduction = outputNoise - inputNoise
        #expect(noiseReduction <= -6.0)
        #expect(noiseReduction >= -40.0)
        let inputVoice = levelDB(mixture, ranges: voiceRanges)
        let outputVoice = levelDB(output, ranges: voiceRanges)
        #expect(abs(outputVoice - inputVoice) <= 1.5)
        #expect(abs(report.inputRMSDBFS - levelDB(mixture, ranges: [0..<mixture.count])) < 1e-6)
        #expect(report.outputRMSDBFS <= report.inputRMSDBFS + 0.01)
        let measured = try #require(report.measuredNoiseReductionDB)
        #expect(measured <= -6.0)
        #expect(measured.isFinite)
    }

    @Test("zero strength bypasses the gate bit for bit")
    func zeroStrengthBypass() throws {
        let mixture = speechMixture()
        let options = AudioDenoiseOptions(strength: 0)
        let result = try AudioDenoiser.denoise(
            samples: [mixture],
            sampleRate: speechRate,
            options: options
        )
        #expect(result.channels[0] == mixture)
        #expect(result.report.strength == 0)
        #expect(result.report.noiseProfileSource == .estimated)
        #expect(abs(result.report.outputRMSDBFS - result.report.inputRMSDBFS) < 1e-12)
        let measured = try #require(result.report.measuredNoiseReductionDB)
        #expect(abs(measured) < 1e-9)
        #expect(abs(result.report.effectiveMaximumReductionDB) < 1e-6)
    }

    @Test("stronger strength suppresses more noise while keeping voice intact")
    func strengthScalesReduction() throws {
        let mixture = speechMixture()
        let gentle = AudioDenoiseOptions(strength: 0.2)
        let strong = AudioDenoiseOptions(strength: 0.9)
        let gentleResult = try AudioDenoiser.denoise(
            samples: [mixture],
            sampleRate: speechRate,
            options: gentle
        )
        let strongResult = try AudioDenoiser.denoise(
            samples: [mixture],
            sampleRate: speechRate,
            options: strong
        )
        let gentleReduction = try #require(gentleResult.report.measuredNoiseReductionDB)
        let strongReduction = try #require(strongResult.report.measuredNoiseReductionDB)
        #expect(gentleReduction < 0)
        #expect(strongReduction < gentleReduction - 1.0)
        let inputVoice = levelDB(mixture, ranges: voiceRanges)
        let strongVoice = levelDB(strongResult.channels[0], ranges: voiceRanges)
        #expect(abs(strongVoice - inputVoice) <= 1.5)
    }

    @Test("provided noise profiles are honored and validated")
    func providedNoiseProfile() throws {
        let mixture = speechMixture()
        let profile = try AudioDenoiser.estimateNoiseProfile(
            samples: mixture,
            sampleRate: speechRate
        )
        #expect(profile.count == 1_025)
        #expect(profile.allSatisfy { $0.isFinite && $0 >= 0 })
        let options = AudioDenoiseOptions(strength: 0.9, noiseProfile: profile)
        let result = try AudioDenoiser.denoise(
            samples: [mixture],
            sampleRate: speechRate,
            options: options
        )
        #expect(result.report.noiseProfileSource == .provided)
        #expect(result.report.noiseProfileFrames == 0)
        let measured = try #require(result.report.measuredNoiseReductionDB)
        #expect(measured <= -6.0)

        let wrongLength = AudioDenoiseOptions(noiseProfile: [Float](repeating: 0, count: 10))
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(samples: [mixture], sampleRate: speechRate, options: wrongLength)
        } == .invalidNoiseProfile(expectedBins: 1_025, actualBins: 10))
        let negative = AudioDenoiseOptions(noiseProfile: [Float](repeating: -1, count: 1_025))
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(samples: [mixture], sampleRate: speechRate, options: negative)
        } == .invalidOptions("noiseProfile values must be finite and non-negative"))
    }

    @Test("empty and mismatched buffers raise typed errors")
    func bufferErrors() {
        let mixture = speechMixture()
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(samples: [], sampleRate: speechRate)
        } == .emptyAudio)
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(samples: [[]], sampleRate: speechRate)
        } == .emptyAudio)
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(
                samples: [mixture, Array(mixture.dropLast())],
                sampleRate: speechRate
            )
        } == .invalidOptions("all channels must contain the same number of frames"))
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(samples: [mixture], sampleRate: 0)
        } == .invalidOptions("sampleRate must be finite and positive"))
        let emptyProfile = AudioDenoiseOptions(noiseProfile: [])
        #expect(denoiseFailure {
            try AudioDenoiser.denoise(samples: [mixture], sampleRate: speechRate, options: emptyProfile)
        } == .invalidNoiseProfile(expectedBins: 1_025, actualBins: 0))
    }

    @Test("out-of-range tuning parameters raise invalidOptions")
    func invalidOptions() {
        let mixture = speechMixture()
        let invalid: [AudioDenoiseOptions] = [
            AudioDenoiseOptions(strength: 1.5),
            AudioDenoiseOptions(strength: -0.1),
            AudioDenoiseOptions(frameSize: 1_000),
            AudioDenoiseOptions(frameSize: 128),
            AudioDenoiseOptions(maximumReductionDB: -1),
            AudioDenoiseOptions(maximumReductionDB: 121),
            AudioDenoiseOptions(noiseProfilePercentile: 0),
            AudioDenoiseOptions(noiseProfilePercentile: 1.2)
        ]
        for options in invalid {
            expectInvalidDenoiseOptions {
                try AudioDenoiser.denoise(samples: [mixture], sampleRate: speechRate, options: options)
            }
        }
    }

    @Test("file denoise writes 16-bit stereo WAV with expected duration")
    func writes16BitStereoWAV() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let mixture = speechMixture()
        let right = mixture.map { $0 * 0.8 }
        let inputURL = directory.appendingPathComponent("input.wav")
        let outputURL = directory.appendingPathComponent("output.wav")
        try writeWAV(channels: [mixture, right], sampleRate: speechRate, to: inputURL)
        let options = AudioDenoiseOptions(strength: 0.9, frameSize: 2_048, outputFormat: .pcm16)
        let report = try await AudioDenoiser.denoise(input: inputURL, output: outputURL, options: options)
        #expect(report.sampleRate == speechRate)
        #expect(report.channelCount == 2)
        #expect(report.frameCount == 32_000)
        #expect(abs(report.durationSeconds - 2.0) < 1e-9)
        #expect(report.outputFormat == .pcm16)
        #expect(report.noiseProfileSource == .estimated)
        #expect(report.noiseProfileFrames > 0)
        let measured = try #require(report.measuredNoiseReductionDB)
        #expect(measured <= -6.0)

        let file = try AVAudioFile(forReading: outputURL)
        #expect(file.fileFormat.commonFormat == .pcmFormatInt16)
        #expect(file.fileFormat.sampleRate == speechRate)
        #expect(file.fileFormat.channelCount == 2)
        #expect(abs(Double(file.length) - 32_000) <= 2)
        let decoded = try readWAV(url: outputURL)
        #expect(decoded.sampleRate == speechRate)
        #expect(decoded.channels.count == 2)
        #expect(decoded.channels.allSatisfy { $0.count == 32_000 })
        let leftOutput = decoded.channels[0]
        let inputNoise = levelDB(mixture, ranges: noiseRanges)
        let outputNoise = levelDB(leftOutput, ranges: noiseRanges)
        #expect(outputNoise - inputNoise <= -6.0)
        let inputVoice = levelDB(mixture, ranges: voiceRanges)
        let outputVoice = levelDB(leftOutput, ranges: voiceRanges)
        #expect(abs(outputVoice - inputVoice) <= 1.5)
        #expect(levelDB(decoded.channels[1], ranges: voiceRanges) > -60)
    }

    @Test("file denoise writes float32 mono WAV")
    func writesFloat32MonoWAV() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let mixture = speechMixture()
        let inputURL = directory.appendingPathComponent("input.wav")
        let outputURL = directory.appendingPathComponent("output.wav")
        try writeWAV(channels: [mixture], sampleRate: speechRate, to: inputURL)
        let options = AudioDenoiseOptions(strength: 0.9, frameSize: 2_048, outputFormat: .float32)
        let report = try await AudioDenoiser.denoise(input: inputURL, output: outputURL, options: options)
        #expect(report.channelCount == 1)
        #expect(report.frameCount == 32_000)
        #expect(report.outputFormat == .float32)
        #expect(report.sampleRate == speechRate)
        let file = try AVAudioFile(forReading: outputURL)
        #expect(file.fileFormat.commonFormat == .pcmFormatFloat32)
        #expect(file.fileFormat.channelCount == 1)
        #expect(abs(Double(file.length) - 32_000) <= 2)
        let decoded = try readWAV(url: outputURL)
        #expect(decoded.sampleRate == speechRate)
        #expect(decoded.channels.count == 1)
        let output = decoded.channels[0]
        let inputNoise = levelDB(mixture, ranges: noiseRanges)
        let outputNoise = levelDB(output, ranges: noiseRanges)
        #expect(outputNoise - inputNoise <= -6.0)
        let inputVoice = levelDB(mixture, ranges: voiceRanges)
        let outputVoice = levelDB(output, ranges: voiceRanges)
        #expect(abs(outputVoice - inputVoice) <= 1.5)
    }

    @Test("file errors are typed for missing input, silent video, and unsupported output")
    func fileErrors() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = directory.appendingPathComponent("missing.wav")
        let output = directory.appendingPathComponent("output.wav")
        do {
            _ = try await AudioDenoiser.denoise(input: missing, output: output)
            Issue.record("expected unreadable")
        } catch {
            #expect(error == .unreadable(missing))
        }
        let videoURL = directory.appendingPathComponent("silent.mov")
        try await TestMediaFactory.makeVideoWithoutAudio(at: videoURL, duration: 0.3)
        do {
            _ = try await AudioDenoiser.denoise(input: videoURL, output: output)
            Issue.record("expected noAudioTrack")
        } catch {
            #expect(error == .noAudioTrack(videoURL))
        }
        let unsupported = directory.appendingPathComponent("out.mp3")
        do {
            _ = try await AudioDenoiser.denoise(input: missing, output: unsupported)
            Issue.record("expected unsupportedOutputFormat")
        } catch {
            #expect(error == .unsupportedOutputFormat(unsupported))
        }
    }
}
