import Foundation
import Testing
@testable import RenderPipeline

private let rate = 48_000.0

private func sine(
    frequency: Double,
    amplitude: Double,
    seconds: Double,
    phase: Double = 0
) -> [Float] {
    let count = Int(seconds * rate)
    return (0..<count).map { index in
        let time = Double(index) / rate
        return Float(amplitude * sin(2 * .pi * frequency * time + phase))
    }
}

private func silence(seconds: Double) -> [Float] {
    [Float](repeating: 0, count: Int(seconds * rate))
}

@Suite("Loudness analyzer")
struct LoudnessAnalyzerTests {
    @Test("stereo 997 Hz at -20 dBFS peak reads about -20 LUFS")
    func stereoReferenceTone() {
        let tone = sine(frequency: 997, amplitude: 0.1, seconds: 5)
        let report = LoudnessAnalyzer.analyze(
            samples: [tone, tone],
            sampleRate: rate
        )
        #expect(abs(report.integratedLoudness - -20.04) < 0.2)
        #expect(abs(report.samplePeak - -20.0) < 0.05)
        #expect(report.channelCount == 2)
        #expect(abs(report.durationSeconds - 5) < 0.01)
        #expect(report.shortTermMax.isFinite)
        #expect(report.loudnessRange != nil)
    }

    @Test("a single channel reads 3 LU lower than the same stereo signal")
    func monoIsThreeLower() {
        let tone = sine(frequency: 997, amplitude: 0.1, seconds: 5)
        let mono = LoudnessAnalyzer.analyze(samples: [tone], sampleRate: rate)
        let stereo = LoudnessAnalyzer.analyze(samples: [tone, tone], sampleRate: rate)
        #expect(abs(mono.integratedLoudness - -23.04) < 0.2)
        #expect(abs((stereo.integratedLoudness - mono.integratedLoudness) - 3.01) < 0.1)
    }

    @Test("silence reports undefined loudness and no range")
    func silenceIsUndefined() {
        let report = LoudnessAnalyzer.analyze(
            samples: [silence(seconds: 2), silence(seconds: 2)],
            sampleRate: rate
        )
        #expect(report.integratedIsDefined == false)
        #expect(report.integratedLoudness == -.infinity)
        #expect(report.truePeak == -.infinity)
        #expect(report.samplePeak == -.infinity)
        #expect(report.loudnessRange == nil)
        #expect(report.gain(toTarget: -14) == nil)
    }

    @Test("clips shorter than one 400 ms block have no integrated loudness")
    func shortClip() {
        let tone = sine(frequency: 997, amplitude: 0.1, seconds: 0.2)
        let report = LoudnessAnalyzer.analyze(samples: [tone, tone], sampleRate: rate)
        #expect(report.integratedIsDefined == false)
        #expect(report.samplePeak.isFinite)
        #expect(report.truePeak.isFinite)
        #expect(report.shortTermMax == -.infinity)
        #expect(report.loudnessRange == nil)
    }

    @Test("the absolute gate drops silence blocks from the integrated value")
    func absoluteGate() {
        let tone = sine(frequency: 997, amplitude: 0.1, seconds: 2)
        let silent = silence(seconds: 8)
        let report = LoudnessAnalyzer.analyze(
            samples: [tone + silent, tone + silent],
            sampleRate: rate
        )
        #expect(abs(report.integratedLoudness - -20.04) < 0.6)
    }

    @Test("the relative gate ignores material 10 LU below the programme")
    func relativeGate() {
        let loud = sine(frequency: 997, amplitude: 0.1, seconds: 4)
        let quiet = sine(frequency: 997, amplitude: 0.01, seconds: 4)
        let report = LoudnessAnalyzer.analyze(
            samples: [loud + quiet, loud + quiet],
            sampleRate: rate
        )
        #expect(report.integratedIsDefined)
        #expect(abs(report.integratedLoudness - -20.04) < 0.6)
    }

    @Test("true peak recovers inter-sample overs that sample peak misses")
    func truePeakOversampling() {
        // fs/4 sine at 45 degrees: every sample sits at +/-0.3535 while the
        // real waveform reaches 0.5 (-6.02 dBTP).
        let tone = sine(
            frequency: 12_000,
            amplitude: 0.5,
            seconds: 0.5,
            phase: .pi / 4
        )
        let report = LoudnessAnalyzer.analyze(samples: [tone], sampleRate: rate)
        #expect(abs(report.samplePeak - -9.03) < 0.05)
        #expect(report.truePeak > report.samplePeak + 2.0)
        #expect(abs(report.truePeak - -6.02) < 0.6)
    }

    @Test("loudness range reflects a 10 LU level change")
    func loudnessRange() {
        let loud = sine(frequency: 997, amplitude: 0.1, seconds: 5)
        let quiet = sine(frequency: 997, amplitude: 0.0316, seconds: 5)
        let report = LoudnessAnalyzer.analyze(
            samples: [loud + quiet, loud + quiet],
            sampleRate: rate
        )
        let range = report.loudnessRange ?? 0
        #expect(range > 7)
        #expect(range < 11)
        let gain = report.gain(toTarget: -14)
        #expect(gain != nil)
        #expect(gain ?? 0 > 0)
    }

    @Test("measures the audio track of a real media file")
    func measuresMediaFile() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("loudness-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tone.mov")
        try await TestMediaFactory.makeVideoWithAudio(at: url, duration: 1.5)

        let report = try await LoudnessAnalyzer.analyze(url: url)
        #expect(report.channelCount == 1)
        #expect(report.sampleRate == 44_100)
        #expect(abs(report.durationSeconds - 1.5) < 0.2)
        #expect(report.integratedIsDefined)
        #expect(report.samplePeak.isFinite)
    }

    @Test("rejects files without an audio track")
    func noAudioTrack() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("loudness-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("silent.mov")
        try await TestMediaFactory.makeVideoWithoutAudio(at: url, duration: 0.5)
        await #expect(throws: LoudnessAnalyzerError.noAudioTrack) {
            _ = try await LoudnessAnalyzer.analyze(url: url)
        }
    }
}
