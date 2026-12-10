import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

func motionRange(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(
        start: RationalTime(num: start, den: 1),
        end: RationalTime(num: end, den: 1)
    )
}

func halfSecondSpeed() -> ClipSpeed {
    (try? ClipSpeed(num: 2, den: 1)) ?? .normal
}

struct ExportedAudio {
    let samples: [Float]
    let sampleRate: Double
    let channels: Int
}

/// Decodes the exported audio into interleaved float samples so tests can
/// measure the envelope without depending on a system audio meter.
func exportedAudioSamples(url: URL) async throws -> ExportedAudio {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
        return ExportedAudio(samples: [], sampleRate: 0, channels: 2)
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false
        ]
    )
    reader.add(output)
    guard reader.startReading() else {
        throw reader.error ?? CocoaError(.fileReadUnknown)
    }

    var samples: [Float] = []
    var sampleRate = 0.0
    var channels = 2
    while let sample = output.copyNextSampleBuffer() {
        if sampleRate == 0,
           let format = CMSampleBufferGetFormatDescription(sample),
           let description = CMAudioFormatDescriptionGetStreamBasicDescription(format) {
            sampleRate = description.pointee.mSampleRate
            channels = max(Int(description.pointee.mChannelsPerFrame), 1)
        }
        appendFloatSamples(from: sample, into: &samples)
    }
    return ExportedAudio(
        samples: samples,
        sampleRate: sampleRate,
        channels: channels
    )
}

private func appendFloatSamples(
    from sample: CMSampleBuffer,
    into samples: inout [Float]
) {
    guard let block = CMSampleBufferGetDataBuffer(sample) else {
        return
    }
    var length = 0
    var pointer: UnsafeMutablePointer<Int8>?
    let status = CMBlockBufferGetDataPointer(
        block,
        atOffset: 0,
        lengthAtOffsetOut: nil,
        totalLengthOut: &length,
        dataPointerOut: &pointer
    )
    guard status == kCMBlockBufferNoErr, let pointer else {
        return
    }
    let count = length / MemoryLayout<Float>.size
    let floats = UnsafeRawPointer(pointer)
        .bindMemory(to: Float.self, capacity: count)
    samples.append(contentsOf: UnsafeBufferPointer(start: floats, count: count))
}

func rms(_ audio: ExportedAudio, from start: Double, to end: Double) -> Double {
    rms(
        samples: audio.samples,
        sampleRate: audio.sampleRate,
        channels: audio.channels,
        start: start,
        end: end
    )
}

func rms(
    samples: [Float],
    sampleRate: Double,
    channels: Int = 2,
    start: Double,
    end: Double
) -> Double {
    guard sampleRate > 0, !samples.isEmpty else {
        return 0
    }
    let frameCount = samples.count / max(channels, 1)
    let lower = min(max(Int(start * sampleRate), 0), frameCount)
    let upper = min(max(Int(end * sampleRate), lower), frameCount)
    guard upper > lower else {
        return 0
    }
    var sum = 0.0
    for frame in lower..<upper {
        var mixed = 0.0
        for channel in 0..<max(channels, 1) {
            mixed += Double(samples[frame * channels + channel])
        }
        mixed /= Double(max(channels, 1))
        sum += mixed * mixed
    }
    return (sum / Double(upper - lower)).squareRoot()
}
