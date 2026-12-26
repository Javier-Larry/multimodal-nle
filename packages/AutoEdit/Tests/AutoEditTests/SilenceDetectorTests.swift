import Foundation
import Testing
@testable import AutoEdit

private let silenceRate = 44_100.0

private func sine(_ frequency: Double, amplitude: Float, seconds: Double) -> [Float] {
    let count = Int(seconds * silenceRate)
    return (0..<count).map { index in
        let time = Double(index) / silenceRate
        return amplitude * Float(sin(2 * .pi * frequency * time))
    }
}

private func quiet(seconds: Double, amplitude: Float = 0.0005) -> [Float] {
    let count = Int(seconds * silenceRate)
    return (0..<count).map { index in
        amplitude * Float(sin(2 * .pi * 50 * Double(index) / silenceRate))
    }
}

@Suite("Silence detector")
struct SilenceDetectorTests {
    @Test("keeps two speech spans and trims the silence between them")
    func twoSpans() throws {
        let samples = sine(440, amplitude: 0.4, seconds: 1.0)
            + quiet(seconds: 1.5)
            + sine(440, amplitude: 0.4, seconds: 0.8)
        let options = SilenceDetectionOptions(
            thresholdDb: -30,
            margin: 0.05,
            minimumSilence: 0.2,
            minimumKept: 0.1
        )
        let result = try SilenceDetector.detect(
            samples: samples,
            sampleRate: silenceRate,
            options: options
        )
        #expect(result.kept.count == 2)
        #expect(result.removed.count == 1)
        let first = result.kept[0]
        #expect(abs(first.start - 0) < 0.02)
        #expect(abs(first.end - 1.05) < 0.03)
        let second = result.kept[1]
        #expect(abs(second.start - 2.45) < 0.03)
        #expect(abs(second.end - 3.3) < 0.03)
        #expect(abs(result.removedDuration - 1.4) < 0.06)
        #expect(abs(result.keptDuration + result.removedDuration - result.duration) < 0.001)
    }

    @Test("short gaps below minimumSilence are merged into one span")
    func closesShortGap() throws {
        let samples = sine(440, amplitude: 0.4, seconds: 0.5)
            + quiet(seconds: 0.1)
            + sine(440, amplitude: 0.4, seconds: 0.5)
        let options = SilenceDetectionOptions(
            thresholdDb: -30,
            margin: 0.02,
            minimumSilence: 0.25,
            minimumKept: 0.05
        )
        let result = try SilenceDetector.detect(
            samples: samples,
            sampleRate: silenceRate,
            options: options
        )
        #expect(result.kept.count == 1)
        #expect(result.removed.isEmpty)
    }

    @Test("all-silence input removes the whole clip")
    func allSilence() throws {
        let result = try SilenceDetector.detect(
            samples: quiet(seconds: 1.0),
            sampleRate: silenceRate,
            options: SilenceDetectionOptions(thresholdDb: -30)
        )
        #expect(result.kept.isEmpty)
        #expect(result.removed.count == 1)
        #expect(abs(result.removedDuration - 1.0) < 0.001)
    }

    @Test("adaptive threshold separates speech from a quiet floor")
    func adaptive() throws {
        let samples = quiet(seconds: 1.0)
            + sine(440, amplitude: 0.3, seconds: 1.0)
            + quiet(seconds: 1.0)
        let result = try SilenceDetector.detect(
            samples: samples,
            sampleRate: silenceRate,
            options: SilenceDetectionOptions(
                margin: 0.02,
                minimumSilence: 0.1,
                minimumKept: 0.05
            )
        )
        #expect(result.kept.count == 1)
        #expect(result.thresholdDb < 0)
        #expect(abs(result.kept[0].start - 1.0) < 0.08)
        #expect(abs(result.kept[0].end - 2.0) < 0.08)
    }

    @Test("rejects empty or invalid input")
    func rejectsInvalid() throws {
        #expect(throws: SilenceDetectorError.emptyAudio) {
            _ = try SilenceDetector.detect(samples: [], sampleRate: silenceRate)
        }
        #expect(throws: SilenceDetectorError.emptyAudio) {
            _ = try SilenceDetector.detect(samples: [0.1], sampleRate: 0)
        }
        #expect(throws: SilenceDetectorError.emptyAudio) {
            _ = try SilenceDetector.detect(
                samples: [0.1],
                sampleRate: silenceRate,
                options: SilenceDetectionOptions(margin: -1)
            )
        }
    }
}
