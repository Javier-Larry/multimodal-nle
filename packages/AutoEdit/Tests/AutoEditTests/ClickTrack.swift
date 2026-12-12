import Foundation

/// Minimal 16-bit mono WAV writer used by the beat detection tests.
enum ClickTrack {
    static func write(
        url: URL,
        seconds: Double,
        bpm: Double,
        sampleRate: Int = 44_100
    ) throws {
        let frameCount = Int(seconds * Double(sampleRate))
        var samples = [Int16](repeating: 0, count: frameCount)
        let period = 60 / bpm
        var beat = 0.0
        while beat < seconds - 0.05 {
            addClick(into: &samples, at: beat, sampleRate: sampleRate)
            beat += period
        }
        try writeWAV(url: url, samples: samples, sampleRate: sampleRate)
    }

    private static func addClick(
        into samples: inout [Int16],
        at time: Double,
        sampleRate: Int
    ) {
        let start = Int(time * Double(sampleRate))
        let length = Int(0.04 * Double(sampleRate))
        for offset in 0..<length {
            let index = start + offset
            guard index < samples.count else { break }
            let seconds = Double(offset) / Double(sampleRate)
            let envelope = exp(-seconds * 70)
            let tone = sin(2 * .pi * 2200 * seconds) * 0.55
                + sin(2 * .pi * 95 * seconds) * 0.45
            let value = max(-1, min(1, tone * envelope * 0.85))
            samples[index] = Int16(value * 32_767)
        }
    }

    private static func writeWAV(
        url: URL,
        samples: [Int16],
        sampleRate: Int
    ) throws {
        var data = Data()
        let dataBytes = UInt32(samples.count * 2)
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
        let littleEndian = samples.map { $0.littleEndian }
        littleEndian.withUnsafeBytes { data.append(contentsOf: $0) }
        try data.write(to: url)
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}
