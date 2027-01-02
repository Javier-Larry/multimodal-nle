// swiftlint:disable file_length
@preconcurrency import AVFoundation
import Accelerate
import CoreMedia
import Foundation
import TimelineCore

// MARK: - Errors

/// Failures thrown by `AudioSyncAnalyzer`.
public enum AudioSyncError: Error, Equatable, Sendable {
    /// The file could not be opened or decoded as audio.
    case unreadable(URL)
    /// The file contains no audio track.
    case noAudioTrack(URL)
    /// The audio track cannot be fed to `AVAssetReader` as float PCM.
    case unsupportedFormat
    case emptyReference
    case emptyTarget
    case silentReference
    case silentTarget
    case invalidSampleRate(Double)
    case invalidSearchRange(TimeInterval)
    case invalidMinimumConfidence(Float)
    /// The combined input length exceeds the FFT bound (4,194,304 samples).
    case inputTooLong(maximumCombinedSamples: Int)
    /// No candidate lag had enough overlap to score.
    case insufficientOverlap
    /// vDSP could not create an FFT setup.
    case analysisFailed
    /// The best normalized correlation was below `minimumConfidence`.
    case lowConfidence(best: Float, required: Float)
}

/// Failures thrown by `AudioSyncAnalyzer.timecodeOffset(referenceStart:targetStart:frameRate:)`.
public enum AudioTimecodeError: Error, Equatable, Sendable {
    case invalidFrameRate
    case overflow
}

// MARK: - Results

/// Result of aligning `target` against `reference`.
///
/// `offsetSeconds` follows the correlation lag convention: it is positive
/// when the matching content starts later in `target` (i.e. `target` is
/// delayed relative to `reference`), and negative when the matching content
/// starts later in `reference`.
public struct AudioSyncResult: Sendable, Equatable, Hashable, Codable {
    /// Offset in seconds; positive means `target` is delayed relative to `reference`.
    public let offsetSeconds: Double
    /// Normalized cross-correlation at the winning lag, clamped to `0...1`.
    public let confidence: Float
    /// Sample rate used for alignment (16 kHz for URL inputs).
    public let sampleRate: Double
    /// Number of overlapping samples that produced the winning score.
    public let comparedSamples: Int
    /// Winning lag in samples (`offsetSeconds * sampleRate`).
    public let lagSamples: Int
    /// Length of the compared reference audio in seconds (after capping long inputs).
    public let referenceDurationSeconds: Double
    /// Length of the compared target audio in seconds (after capping long inputs).
    public let targetDurationSeconds: Double

    public init(
        offsetSeconds: Double,
        confidence: Float,
        sampleRate: Double,
        comparedSamples: Int,
        lagSamples: Int,
        referenceDurationSeconds: Double,
        targetDurationSeconds: Double
    ) {
        self.offsetSeconds = offsetSeconds
        self.confidence = confidence
        self.sampleRate = sampleRate
        self.comparedSamples = comparedSamples
        self.lagSamples = lagSamples
        self.referenceDurationSeconds = referenceDurationSeconds
        self.targetDurationSeconds = targetDurationSeconds
    }
}

/// Result of rational timecode offset math at a given frame rate.
public struct AudioTimecodeOffset: Sendable, Equatable, Hashable, Codable {
    /// Exact rational offset `referenceStart - targetStart` in seconds.
    public let offset: RationalTime
    /// Exact offset expressed in frames (`offset * frameRate`); may be fractional for NTSC rates.
    public let exactFrames: RationalTime
    /// Frame count rounded to the nearest integer, halves away from zero.
    public let frames: Int64
    /// Frame-snapped offset (`frames / frameRate`) as seconds.
    public let snappedOffset: RationalTime
    /// Whether `offset` lands exactly on a frame boundary at `frameRate`.
    public let isFrameAligned: Bool

    public init(
        offset: RationalTime,
        exactFrames: RationalTime,
        frames: Int64,
        snappedOffset: RationalTime,
        isFrameAligned: Bool
    ) {
        self.offset = offset
        self.exactFrames = exactFrames
        self.frames = frames
        self.snappedOffset = snappedOffset
        self.isFrameAligned = isFrameAligned
    }
}

// MARK: - Analyzer

/// Offline audio alignment and timecode offset helper.
///
/// URL-based alignment decodes mono 16 kHz float PCM with AVFoundation and
/// runs a normalized (zero-mean-free, unit-energy) cross-correlation over
/// the full lag range using an Accelerate vDSP real FFT. The correlation is
/// deterministic and bounded: reference audio is capped at 20 s and target
/// audio at 60 s, so the FFT length never exceeds 2^21 (8 MiB per float
/// buffer). For longer inputs, trim to the region of interest before calling.
public enum AudioSyncAnalyzer { // swiftlint:disable:this type_body_length
    /// Sample rate used by the URL-based `align` entry points.
    public static let analysisSampleRate: Double = 16_000
    /// Maximum reference duration decoded by the URL-based `align`.
    public static let maximumReferenceSeconds: Double = 20
    /// Maximum target duration decoded by the URL-based `align`.
    public static let maximumTargetSeconds: Double = 60
    /// Default minimum normalized correlation for a valid match.
    public static let defaultMinimumConfidence: Float = 0.6

    /// Combined reference + target sample budget (`fftLength <= 2^22`).
    public static let maximumCombinedSamples: Int = 1 << 22

    private static let silenceRMSThreshold: Double = 1e-4
    private static let minimumOverlapSamples: Int = 64

    private enum Role {
        case reference
        case target
    }

    // MARK: URL alignment

    /// Aligns a target audio/video file against a reference file.
    ///
    /// Both files are decoded to mono 16 kHz float PCM; video containers use
    /// their first audio track. The returned offset is positive when the
    /// target's matching content is delayed relative to the reference.
    ///
    /// - Parameters:
    ///   - reference: Reference audio or video file (first 20 s are used).
    ///   - target: Target audio or video file (first 60 s are used).
    ///   - searchRange: Optional maximum absolute lag in seconds. `nil` searches
    ///     every lag with enough overlap. A finite value must be `>= 0`.
    ///   - minimumConfidence: Required normalized correlation in `0...1`.
    public static func align(
        reference: URL,
        target: URL,
        searchRange: TimeInterval? = nil,
        minimumConfidence: Float = defaultMinimumConfidence
    ) async throws(AudioSyncError) -> AudioSyncResult {
        try validate(searchRange: searchRange, minimumConfidence: minimumConfidence)
        let referenceSamples = try await decodeMonoSamples(
            from: reference,
            maximumSeconds: maximumReferenceSeconds,
            role: .reference
        )
        let targetSamples = try await decodeMonoSamples(
            from: target,
            maximumSeconds: maximumTargetSeconds,
            role: .target
        )
        return try align(
            reference: referenceSamples,
            target: targetSamples,
            sampleRate: analysisSampleRate,
            searchRange: searchRange,
            minimumConfidence: minimumConfidence
        )
    }

    // MARK: Sample alignment

    /// Aligns two mono float sample buffers.
    ///
    /// - Parameters:
    ///   - reference: Mono reference samples.
    ///   - target: Mono target samples. May differ in length from `reference`.
    ///   - sampleRate: Sample rate of both buffers in Hz.
    ///   - searchRange: Optional maximum absolute lag in seconds.
    ///   - minimumConfidence: Required normalized correlation in `0...1`.
    /// - Returns: Offset, confidence, and overlap metadata.
    public static func align( // swiftlint:disable:this cyclomatic_complexity function_body_length
        reference: [Float],
        target: [Float],
        sampleRate: Double = 16_000,
        searchRange: TimeInterval? = nil,
        minimumConfidence: Float = defaultMinimumConfidence
    ) throws(AudioSyncError) -> AudioSyncResult {
        try validate(searchRange: searchRange, minimumConfidence: minimumConfidence)
        guard sampleRate.isFinite, sampleRate > 0 else {
            throw .invalidSampleRate(sampleRate)
        }
        guard !reference.isEmpty else { throw .emptyReference }
        guard !target.isEmpty else { throw .emptyTarget }
        guard rootMeanSquare(reference) > silenceRMSThreshold else { throw .silentReference }
        guard rootMeanSquare(target) > silenceRMSThreshold else { throw .silentTarget }

        let referenceCount = reference.count
        let targetCount = target.count
        let combinedCount = referenceCount + targetCount - 1
        guard combinedCount <= maximumCombinedSamples else {
            throw .inputTooLong(maximumCombinedSamples: maximumCombinedSamples)
        }
        let fftLength = nextPowerOfTwo(atLeast: combinedCount)
        let log2n = vDSP_Length(fftLength.trailingZeroBitCount)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
            throw .analysisFailed
        }
        defer { vDSP_destroy_fftsetup(setup) }

        let correlation = computeCorrelation(
            reference: reference,
            target: target,
            fftLength: fftLength,
            setup: setup,
            log2n: log2n
        )

        let lags = candidateLags(
            referenceCount: referenceCount,
            targetCount: targetCount,
            sampleRate: sampleRate,
            searchRange: searchRange
        )
        let shorter = min(referenceCount, targetCount)
        let minimumOverlap = min(shorter, max(minimumOverlapSamples, shorter / 4))
        let referencePrefix = prefixEnergy(reference)
        let targetPrefix = prefixEnergy(target)
        let scale = 4.0 * Double(fftLength)
        let tieTolerance = 1e-4

        var bestLag = 0
        var bestScore = -Double.infinity
        var bestOverlap = 0
        var hasBest = false

        for lag in lags {
            let lower = max(0, -lag)
            let upper = min(referenceCount, targetCount - lag)
            let overlap = upper - lower
            guard overlap >= minimumOverlap else { continue }
            let referenceEnergy = referencePrefix[upper] - referencePrefix[lower]
            let targetEnergy = targetPrefix[upper + lag] - targetPrefix[lower + lag]
            guard referenceEnergy > 0, targetEnergy > 0 else { continue }
            let correlationIndex = lag >= 0 ? lag : fftLength + lag
            let raw = Double(correlation[correlationIndex]) / scale
            let denominator = (referenceEnergy * targetEnergy).squareRoot()
            let score = max(-1, min(1, raw / denominator))
            if !hasBest
                || score > bestScore + tieTolerance
                || (abs(score - bestScore) <= tieTolerance && abs(lag) < abs(bestLag)) {
                bestLag = lag
                bestScore = score
                bestOverlap = overlap
                hasBest = true
            }
        }

        guard hasBest else { throw .insufficientOverlap }
        guard bestScore >= Double(minimumConfidence) else {
            throw .lowConfidence(best: Float(max(0, bestScore)), required: minimumConfidence)
        }
        let confidence = Float(max(0, min(1, bestScore)))
        return AudioSyncResult(
            offsetSeconds: Double(bestLag) / sampleRate,
            confidence: confidence,
            sampleRate: sampleRate,
            comparedSamples: bestOverlap,
            lagSamples: bestLag,
            referenceDurationSeconds: Double(referenceCount) / sampleRate,
            targetDurationSeconds: Double(targetCount) / sampleRate
        )
    }

    // MARK: Timecode math

    /// Computes the rational timecode offset between two media starts at a frame rate.
    ///
    /// The offset is `referenceStart - targetStart`, matching the sign of
    /// `align`: a target that starts half a second earlier than the reference
    /// yields `+0.5 s` (the target content must be delayed by half a second to
    /// line up with the reference). NTSC rates are represented exactly, e.g.
    /// `RationalTime(num: 30000, den: 1001)`. All arithmetic is overflow-checked
    /// rational math; no floating point is involved.
    ///
    /// - Parameters:
    ///   - referenceStart: Timecode of the reference stream's first frame.
    ///   - targetStart: Timecode of the target stream's first frame.
    ///   - frameRate: Frames per second as an exact fraction; must be positive.
    /// - Throws: `AudioTimecodeError.invalidFrameRate` for non-positive rates,
    ///   `AudioTimecodeError.overflow` when an intermediate value leaves `Int64`.
    public static func timecodeOffset(
        referenceStart: RationalTime,
        targetStart: RationalTime,
        frameRate: RationalTime
    ) throws(AudioTimecodeError) -> AudioTimecodeOffset {
        guard frameRate.num > 0, frameRate.den > 0 else { throw .invalidFrameRate }
        let offset: RationalTime
        do {
            offset = try referenceStart - targetStart
        } catch {
            throw .overflow
        }
        let exactFrames = try rationalProduct(offset, frameRate)
        let frames = try roundedFrames(exactFrames)
        let snappedOffset = try frameSnappedOffset(frames: frames, frameRate: frameRate)
        let aligned = exactFrames.num % exactFrames.den == 0
        return AudioTimecodeOffset(
            offset: offset,
            exactFrames: exactFrames,
            frames: frames,
            snappedOffset: snappedOffset,
            isFrameAligned: aligned
        )
    }

    // MARK: Validation

    private static func validate(
        searchRange: TimeInterval?,
        minimumConfidence: Float
    ) throws(AudioSyncError) {
        if let searchRange {
            guard searchRange.isFinite, searchRange >= 0 else {
                throw .invalidSearchRange(searchRange)
            }
        }
        guard minimumConfidence.isFinite, minimumConfidence >= 0, minimumConfidence <= 1 else {
            throw .invalidMinimumConfidence(minimumConfidence)
        }
    }

    // MARK: Decoding

    private static func decodeMonoSamples( // swiftlint:disable:this cyclomatic_complexity function_body_length
        from url: URL,
        maximumSeconds: Double,
        role: Role
    ) async throws(AudioSyncError) -> [Float] {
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
                AVSampleRateKey: analysisSampleRate,
                AVNumberOfChannelsKey: 1,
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

        let maximumSamples = Int((maximumSeconds * analysisSampleRate).rounded(.down))
        var samples: [Float] = []
        samples.reserveCapacity(min(maximumSamples, 1 << 18))
        var reachedLimit = false
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let totalLength = CMBlockBufferGetDataLength(block)
            let floatCount = totalLength / MemoryLayout<Float>.size
            guard floatCount > 0 else { continue }
            let remaining = maximumSamples - samples.count
            let take = min(floatCount, remaining)
            if take > 0 {
                var chunk = [Float](repeating: 0, count: take)
                let copied = chunk.withUnsafeMutableBytes { raw -> OSStatus in
                    guard let base = raw.baseAddress else { return -1 }
                    return CMBlockBufferCopyDataBytes(
                        block,
                        atOffset: 0,
                        dataLength: take * MemoryLayout<Float>.size,
                        destination: base
                    )
                }
                guard copied == kCMBlockBufferNoErr else { throw .unreadable(url) }
                samples.append(contentsOf: chunk)
            }
            if samples.count >= maximumSamples {
                reachedLimit = true
                break
            }
        }
        if reachedLimit {
            reader.cancelReading()
        } else if reader.status == .failed {
            throw .unreadable(url)
        }
        guard !samples.isEmpty else {
            throw role == .reference ? .emptyReference : .emptyTarget
        }
        return samples
    }

    // MARK: Correlation core

    private static func rootMeanSquare(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        var sumOfSquares: Float = 0
        vDSP_svesq(samples, 1, &sumOfSquares, vDSP_Length(samples.count))
        return sqrt(Double(sumOfSquares) / Double(samples.count))
    }

    private static func prefixEnergy(_ samples: [Float]) -> [Double] {
        var prefix = [Double](repeating: 0, count: samples.count + 1)
        var running = 0.0
        for index in 0..<samples.count {
            let value = Double(samples[index])
            running += value * value
            prefix[index + 1] = running
        }
        return prefix
    }

    private static func nextPowerOfTwo(atLeast value: Int) -> Int {
        var result = 1
        while result < value { result <<= 1 }
        return result
    }

    private static func candidateLags(
        referenceCount: Int,
        targetCount: Int,
        sampleRate: Double,
        searchRange: TimeInterval?
    ) -> ClosedRange<Int> {
        let fullLower = -(referenceCount - 1)
        let fullUpper = targetCount - 1
        guard let searchRange else { return fullLower...fullUpper }
        let radius = (searchRange * sampleRate).rounded()
        let lower = radius >= Double(-fullLower) ? fullLower : -Int(radius)
        let upper = radius >= Double(fullUpper) ? fullUpper : Int(radius)
        return lower...upper
    }

    private static func computeCorrelation(
        reference: [Float],
        target: [Float],
        fftLength: Int,
        setup: FFTSetup,
        log2n: vDSP_Length
    ) -> [Float] {
        let half = fftLength / 2
        let refReal = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let refImag = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let targetReal = UnsafeMutablePointer<Float>.allocate(capacity: half)
        let targetImag = UnsafeMutablePointer<Float>.allocate(capacity: half)
        defer {
            refReal.deallocate()
            refImag.deallocate()
            targetReal.deallocate()
            targetImag.deallocate()
        }
        refReal.initialize(repeating: 0, count: half)
        refImag.initialize(repeating: 0, count: half)
        targetReal.initialize(repeating: 0, count: half)
        targetImag.initialize(repeating: 0, count: half)

        pack(samples: reference, real: refReal, imag: refImag)
        pack(samples: target, real: targetReal, imag: targetImag)
        forwardFFT(real: refReal, imag: refImag, setup: setup, log2n: log2n)
        forwardFFT(real: targetReal, imag: targetImag, setup: setup, log2n: log2n)

        // conj(reference) * target: DC and Nyquist are stored as real scalars,
        // all other bins as packed complex pairs.
        refReal[0] *= targetReal[0]
        refImag[0] *= targetImag[0]
        for bin in 1..<half {
            let referenceReal = refReal[bin]
            let referenceImag = refImag[bin]
            let targetRe = targetReal[bin]
            let targetIm = targetImag[bin]
            refReal[bin] = referenceReal * targetRe + referenceImag * targetIm
            refImag[bin] = referenceReal * targetIm - referenceImag * targetRe
        }
        inverseFFT(real: refReal, imag: refImag, setup: setup, log2n: log2n)

        var correlation = [Float](repeating: 0, count: fftLength)
        for bin in 0..<half {
            correlation[2 * bin] = refReal[bin]
            correlation[2 * bin + 1] = refImag[bin]
        }
        return correlation
    }

    private static func pack(
        samples: [Float],
        real: UnsafeMutablePointer<Float>,
        imag: UnsafeMutablePointer<Float>
    ) {
        for index in stride(from: 0, to: samples.count, by: 2) {
            real[index / 2] = samples[index]
            if index + 1 < samples.count {
                imag[index / 2] = samples[index + 1]
            }
        }
    }

    private static func forwardFFT(
        real: UnsafeMutablePointer<Float>,
        imag: UnsafeMutablePointer<Float>,
        setup: FFTSetup,
        log2n: vDSP_Length
    ) {
        var split = DSPSplitComplex(realp: real, imagp: imag)
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
    }

    private static func inverseFFT(
        real: UnsafeMutablePointer<Float>,
        imag: UnsafeMutablePointer<Float>,
        setup: FFTSetup,
        log2n: vDSP_Length
    ) {
        var split = DSPSplitComplex(realp: real, imagp: imag)
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_INVERSE))
    }

    // MARK: Rational helpers

    private static func rationalProduct(
        _ value: RationalTime,
        _ multiplier: RationalTime
    ) throws(AudioTimecodeError) -> RationalTime {
        let (num, numOverflow) = value.num.multipliedReportingOverflow(by: multiplier.num)
        let (den, denOverflow) = value.den.multipliedReportingOverflow(by: multiplier.den)
        guard !numOverflow, !denOverflow, den > 0, num != Int64.min else { throw .overflow }
        do {
            return try RationalTime(num: num, den: den)
        } catch {
            throw .overflow
        }
    }

    /// `frames / frameRate` as seconds: `frames * frameRate.den / frameRate.num`.
    private static func frameSnappedOffset(
        frames: Int64,
        frameRate: RationalTime
    ) throws(AudioTimecodeError) -> RationalTime {
        let (num, mulOverflow) = frames.multipliedReportingOverflow(by: frameRate.den)
        guard !mulOverflow, frameRate.num > 0, num != Int64.min else { throw .overflow }
        do {
            return try RationalTime(num: num, den: frameRate.num)
        } catch {
            throw .overflow
        }
    }

    private static func roundedFrames(_ exactFrames: RationalTime) throws(AudioTimecodeError) -> Int64 {
        let denominator = UInt64(exactFrames.den)
        let magnitude = exactFrames.num.magnitude
        let (quotient, remainder) = magnitude.quotientAndRemainder(dividingBy: denominator)
        let roundsUp = remainder >= denominator - remainder
        let rounded = quotient + (roundsUp ? 1 : 0)
        guard rounded <= UInt64(Int64.max) else { throw .overflow }
        let signed = Int64(rounded)
        return exactFrames.num >= 0 ? signed : -signed
    }
}
// swiftlint:enable file_length
