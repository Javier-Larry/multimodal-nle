import AVFoundation
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Music structure analyzer")
struct MusicStructureAnalyzerTests {
    private func tempURL(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("music-structure-\(UUID().uuidString)-\(name)")
    }

    private func writeWAV(url: URL, samples: [Float], sampleRate: Int = 44_100) throws {
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32_700) }
        var data = Data()
        let dataBytes = UInt32(pcm.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        appendUInt32(&data, 36 + dataBytes)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendUInt32(&data, 16)
        appendUInt16(&data, 1)
        appendUInt16(&data, 1)
        appendUInt32(&data, UInt32(sampleRate))
        appendUInt32(&data, UInt32(sampleRate * 2))
        appendUInt16(&data, 2)
        appendUInt16(&data, 16)
        data.append(contentsOf: Array("data".utf8))
        appendUInt32(&data, dataBytes)
        let little = pcm.map { $0.littleEndian }
        little.withUnsafeBytes { data.append(contentsOf: $0) }
        try data.write(to: url)
    }

    private func appendUInt32(_ data: inout Data, _ value: UInt32) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    private func appendUInt16(_ data: inout Data, _ value: UInt16) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    /// 120 BPM clicks, quiet for the first half then loud for the second, so a
    /// bar-aligned boundary at the midpoint is unambiguous.
    private func makeContrastTrack(seconds: Double = 16) -> [Float] {
        let sampleRate = 44_100.0
        var samples = [Float](repeating: 0, count: Int(seconds * sampleRate))
        let period = 0.5
        var beat = 0.0
        while beat < seconds - 0.05 {
            let amplitude: Float = beat < seconds / 2 ? 0.12 : 0.85
            let start = Int(beat * sampleRate)
            let length = Int(0.04 * sampleRate)
            for offset in 0..<length where start + offset < samples.count {
                let sampleTime = Double(offset) / sampleRate
                let envelope = exp(-sampleTime * 70)
                let tone = sin(2 * .pi * 2200 * sampleTime) * 0.55
                    + sin(2 * .pi * 95 * sampleTime) * 0.45
                samples[start + offset] += Float(tone * envelope) * amplitude
            }
            beat += period
        }
        return samples
    }

    @Test("a quiet-then-loud 120 BPM track yields intro and peak sections at the boundary")
    func detectsSections() async throws {
        let url = tempURL("contrast.wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeWAV(url: url, samples: makeContrastTrack())

        let analyzer = MusicStructureAnalyzer()
        let structure = try await analyzer.analyze(url: url)
        #expect(abs(structure.bpm - 120) < 3)
        #expect(structure.beatsPerBar == 4)
        #expect(structure.sections.count >= 2)
        let intro = try #require(structure.sections.first)
        #expect(intro.label == .intro)
        #expect(abs(EditTime.seconds(intro.end) - 8) < 0.7)
        let peak = try #require(structure.sections.first { $0.label == .peak })
        #expect(peak.energy > intro.energy + 0.3)
        #expect(peak.start >= intro.end)
        #expect(!structure.phraseBoundaries.isEmpty)
        #expect(structure.confidence > 0.45)
        let last = try #require(structure.sections.last)
        #expect(abs(EditTime.seconds(last.end) - 16) < 0.05)
    }

    @Test("analysis is deterministic and labels silence as unknown with low confidence")
    func silenceAndDeterminism() async throws {
        let silent = tempURL("silent.wav")
        defer { try? FileManager.default.removeItem(at: silent) }
        try writeWAV(url: silent, samples: [Float](repeating: 0, count: 44_100 * 4))

        let analyzer = MusicStructureAnalyzer()
        let first = try await analyzer.analyze(url: silent)
        let second = try await analyzer.analyze(url: silent)
        #expect(first == second)
        #expect(first.sections.allSatisfy { $0.label == .unknown })
        #expect(first.confidence < 0.3)
        #expect(first.sections.allSatisfy { $0.energy == 0 })
    }

    @Test("short or unreadable audio fails with a structured error")
    func errors() async throws {
        let short = tempURL("short.wav")
        defer { try? FileManager.default.removeItem(at: short) }
        try writeWAV(url: short, samples: [Float](repeating: 0.1, count: 1000))
        let analyzer = MusicStructureAnalyzer()

        await #expect(throws: MusicStructureAnalysisError.audioTooShort) {
            _ = try await analyzer.analyze(url: short)
        }
        let missing = tempURL("missing.wav")
        await #expect(throws: MusicStructureAnalysisError.unreadableAudio(missing)) {
            _ = try await analyzer.analyze(url: missing)
        }
    }
}
