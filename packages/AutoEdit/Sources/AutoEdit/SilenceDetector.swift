import Accelerate
import AVFoundation
import Foundation

public enum SilenceDetectorError: Error, Equatable, Sendable {
    case unreadableAudio(URL)
    case noAudioTrack(URL)
    case emptyAudio
}

/// A half-open time span in seconds.
public struct SilenceSpan: Hashable, Sendable, Codable, Equatable {
    public let start: Double
    public let end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    public var duration: Double { end - start }
}

public struct SilenceDetectionOptions: Hashable, Sendable {
    /// RMS window length in seconds.
    public var windowSeconds: Double
    /// Step between RMS frames in seconds.
    public var hopSeconds: Double
    /// Fixed threshold in dBFS; nil picks an adaptive threshold between the
    /// noise floor and the loudest speech frames.
    public var thresholdDb: Double?
    /// Extra audio kept before and after every speech span.
    public var margin: Double
    /// Gaps shorter than this are not cut, so the edit stays natural.
    public var minimumSilence: Double
    /// Media shorter than this is never kept on its own.
    public var minimumKept: Double

    public init(
        windowSeconds: Double = 0.02,
        hopSeconds: Double = 0.01,
        thresholdDb: Double? = nil,
        margin: Double = 0.12,
        minimumSilence: Double = 0.3,
        minimumKept: Double = 0.15
    ) {
        self.windowSeconds = windowSeconds
        self.hopSeconds = hopSeconds
        self.thresholdDb = thresholdDb
        self.margin = margin
        self.minimumSilence = minimumSilence
        self.minimumKept = minimumKept
    }
}

public struct SilenceDetectionResult: Hashable, Sendable {
    /// Spans that should remain in the edit.
    public let kept: [SilenceSpan]
    /// Spans that can be removed (the complement of `kept`).
    public let removed: [SilenceSpan]
    public let duration: Double
    public let thresholdDb: Double

    public var removedDuration: Double {
        removed.reduce(0) { $0 + $1.duration }
    }

    public var keptDuration: Double {
        kept.reduce(0) { $0 + $1.duration }
    }
}

/// Energy-based silence detection with margin and minimum-silence smoothing.
///
/// The RMS envelope is thresholded against either a fixed dBFS level or an
/// adaptive level between the measured noise floor and speech peaks. Detected
/// speech spans are padded by `margin`, then gaps shorter than
/// `minimumSilence` are closed so the resulting cut list does not chatter.
/// The result is a plain list of keep spans; turning that into timeline edits
/// stays deterministic and reviewable.
public enum SilenceDetector {
    // swiftlint:disable:next function_body_length
    public static func detect(
        samples: [Float],
        sampleRate: Double,
        options: SilenceDetectionOptions = SilenceDetectionOptions()
    ) throws -> SilenceDetectionResult {
        guard sampleRate > 0, !samples.isEmpty else {
            throw SilenceDetectorError.emptyAudio
        }
        let duration = Double(samples.count) / sampleRate
        guard options.windowSeconds > 0, options.hopSeconds > 0,
              options.margin >= 0, options.minimumSilence >= 0,
              options.minimumKept >= 0
        else {
            throw SilenceDetectorError.emptyAudio
        }
        let window = max(1, Int((options.windowSeconds * sampleRate).rounded()))
        let hop = max(1, Int((options.hopSeconds * sampleRate).rounded()))
        let frameCount = max(0, (samples.count - window) / hop + 1)
        guard frameCount > 0 else {
            // Shorter than one window: the whole clip is one span.
            let span = SilenceSpan(start: 0, end: duration)
            return SilenceDetectionResult(
                kept: [span],
                removed: [],
                duration: duration,
                thresholdDb: options.thresholdDb ?? -60
            )
        }

        var envelope = [Double](repeating: 0, count: frameCount)
        for index in 0..<frameCount {
            let offset = index * hop
            var rms: Float = 0
            samples.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                vDSP_rmsqv(base + offset, 1, &rms, vDSP_Length(window))
            }
            envelope[index] = Double(rms)
        }

        let threshold = options.thresholdDb
            ?? adaptiveThreshold(envelope: envelope)

        var speechFrames: [Bool] = envelope.map { value in
            value > 0 && 20 * log10(max(value, 1e-12)) > threshold
        }
        // Merge tiny holes inside speech before building spans; otherwise a
        // natural consonant pause would split one sentence into shards.
        closeShortGaps(
            mask: &speechFrames,
            maxGapFrames: Int((options.margin / options.hopSeconds).rounded(.up))
        )

        var spans: [SilenceSpan] = []
        var index = 0
        let frameDuration = options.hopSeconds
        while index < frameCount {
            guard speechFrames[index] else {
                index += 1
                continue
            }
            let startIndex = index
            while index < frameCount, speechFrames[index] {
                index += 1
            }
            let start = Double(startIndex) * frameDuration
            let end = min(Double(index - 1) * frameDuration + options.windowSeconds, duration)
            spans.append(
                SilenceSpan(
                    start: max(0, start - options.margin),
                    end: min(duration, end + options.margin)
                )
            )
        }
        spans = merge(spans: spans, minimumGap: options.minimumSilence)
        spans = spans.filter { $0.duration >= options.minimumKept }
        let kept = spans.map {
            SilenceSpan(start: max(0, $0.start), end: min(duration, $0.end))
        }
        let removed = complement(kept: kept, duration: duration)
        return SilenceDetectionResult(
            kept: kept,
            removed: removed,
            duration: duration,
            thresholdDb: threshold
        )
    }

    /// Decodes the audio track of an audio or video file and detects silence.
    public static func analyze(
        url: URL,
        options: SilenceDetectionOptions = SilenceDetectionOptions()
    ) async throws -> SilenceDetectionResult {
        let sampleRate = 44_100.0
        let samples: [Float]
        do {
            samples = try await BeatAnalyzer.decodeMono(
                url: url,
                sampleRate: sampleRate
            )
        } catch BeatAnalyzerError.noAudioTrack {
            throw SilenceDetectorError.noAudioTrack(url)
        } catch {
            throw SilenceDetectorError.unreadableAudio(url)
        }
        guard !samples.isEmpty else {
            throw SilenceDetectorError.emptyAudio
        }
        return try detect(samples: samples, sampleRate: sampleRate, options: options)
    }

    private static func adaptiveThreshold(envelope: [Double]) -> Double {
        let decibels = envelope.map { 20 * log10(max($0, 1e-12)) }
        let sorted = decibels.sorted()
        let floor = percentile(sorted, 0.1)
        let peak = percentile(sorted, 0.99)
        // A loud, clean recording gets a high threshold; noisy rooms keep a
        // lower one so speech still passes.
        return max(min(floor + 8, peak - 12), peak - 35)
    }

    private static func percentile(_ sorted: [Double], _ fraction: Double) -> Double {
        guard !sorted.isEmpty else { return -120 }
        let position = fraction * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        let mix = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * mix
    }

    private static func closeShortGaps(mask: inout [Bool], maxGapFrames: Int) {
        guard maxGapFrames > 0 else { return }
        var index = 0
        while index < mask.count {
            guard mask[index] else {
                index += 1
                continue
            }
            // Find a run of false frames followed by speech within the cap.
            var gapStart = index
            while gapStart < mask.count, mask[gapStart] {
                gapStart += 1
            }
            var gapEnd = gapStart
            while gapEnd < mask.count, !mask[gapEnd] {
                gapEnd += 1
            }
            if gapStart > index, gapEnd < mask.count, gapEnd - gapStart <= maxGapFrames {
                for position in gapStart..<gapEnd {
                    mask[position] = true
                }
            }
            index = max(gapEnd, gapStart + 1)
        }
    }

    private static func merge(
        spans: [SilenceSpan],
        minimumGap: Double
    ) -> [SilenceSpan] {
        var merged: [SilenceSpan] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, span.start - last.end < minimumGap {
                merged[merged.count - 1] = SilenceSpan(
                    start: last.start,
                    end: max(last.end, span.end)
                )
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    private static func complement(
        kept: [SilenceSpan],
        duration: Double
    ) -> [SilenceSpan] {
        var removed: [SilenceSpan] = []
        var cursor = 0.0
        for span in kept {
            if span.start > cursor {
                removed.append(SilenceSpan(start: cursor, end: span.start))
            }
            cursor = max(cursor, span.end)
        }
        if cursor < duration {
            removed.append(SilenceSpan(start: cursor, end: duration))
        }
        return removed.filter { $0.duration > 0.0001 }
    }
}
