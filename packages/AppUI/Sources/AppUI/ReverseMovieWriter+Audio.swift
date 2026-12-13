import AVFoundation
import Foundation
import TimelineCore

extension ReverseMovieWriter {
    static func displaySize(of track: AVAssetTrack) async throws -> CGSize {
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        let width = max(2, Int(abs(rect.width).rounded(.up)))
        let height = max(2, Int(abs(rect.height).rounded(.up)))
        return CGSize(
            width: width - width % 2,
            height: height - height % 2
        )
    }

    static func move(_ source: URL, to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: source, to: destination)
    }

    static func reverseAudio(
        asset: AVAsset,
        tracks: [AVAssetTrack],
        range: TimeRange,
        output: URL
    ) async throws {
        guard let track = tracks.first else { return }
        let samples = try await readSamples(
            asset: asset,
            track: track,
            range: range
        )
        let channels = 2
        let frameCount = samples.count / channels
        guard frameCount > 0 else {
            throw ReverseMovieError.readFailed
        }
        let reversed = try reversedSamples(
            samples,
            frameCount: frameCount,
            channels: channels
        )
        try writeWAV(
            reversed,
            frameCount: frameCount,
            channels: channels,
            output: output
        )
    }

    private static func readSamples(
        asset: AVAsset,
        track: AVAssetTrack,
        range: TimeRange
    ) async throws -> [Float] {
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(
            start: CMTime(
                seconds: seconds(range.start),
                preferredTimescale: 600
            ),
            duration: CMTime(
                seconds: seconds(range.duration),
                preferredTimescale: 600
            )
        )
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2
        ]
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: settings
        )
        reader.add(output)
        guard reader.startReading() else {
            throw ReverseMovieError.readFailed
        }
        var samples: [Float] = []
        while let sampleBuffer = output.copyNextSampleBuffer() {
            appendSamples(from: sampleBuffer, to: &samples)
        }
        guard reader.status == .completed else {
            throw ReverseMovieError.readFailed
        }
        return samples
    }

    private static func appendSamples(
        from sampleBuffer: CMSampleBuffer,
        to samples: inout [Float]
    ) {
        guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            return
        }
        var length = 0
        var pointer: UnsafeMutablePointer<Int8>?
        CMBlockBufferGetDataPointer(
            block,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &length,
            dataPointerOut: &pointer
        )
        guard let pointer else { return }
        let count = length / MemoryLayout<Float>.size
        pointer.withMemoryRebound(to: Float.self, capacity: count) {
            samples.append(
                contentsOf: UnsafeBufferPointer(start: $0, count: count)
            )
        }
    }

    private static func reversedSamples(
        _ samples: [Float],
        frameCount: Int,
        channels: Int
    ) throws -> [Float] {
        guard frameCount <= Int(UInt32.max) else {
            throw ReverseMovieError.readFailed
        }
        var reversed = [Float](repeating: 0, count: frameCount * channels)
        for frame in 0..<frameCount {
            let source = (frameCount - 1 - frame) * channels
            let target = frame * channels
            for channel in 0..<channels {
                reversed[target + channel] = samples[source + channel]
            }
        }
        return reversed
    }

    private static func writeWAV(
        _ samples: [Float],
        frameCount: Int,
        channels: Int,
        output: URL
    ) throws {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: AVAudioChannelCount(channels),
            interleaved: false
        ) else {
            throw ReverseMovieError.writeFailed
        }
        let file = try AVAudioFile(
            forWriting: output,
            settings: format.settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: AVAudioFrameCount(frameCount)
        ), let channelData = buffer.floatChannelData else {
            throw ReverseMovieError.writeFailed
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        for frame in 0..<frameCount {
            for channel in 0..<channels {
                channelData[channel][frame] = samples[frame * channels + channel]
            }
        }
        try file.write(from: buffer)
    }

    static func mux(
        video: URL,
        audio: URL,
        output: URL
    ) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        guard let videoTrack = try await videoAsset
            .loadTracks(withMediaType: .video)
            .first,
            let audioTrack = try await audioAsset
                .loadTracks(withMediaType: .audio)
                .first,
            let compositionVideo = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ),
            let compositionAudio = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
            throw ReverseMovieError.writeFailed
        }
        let videoDuration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        let duration = CMTimeMinimum(videoDuration, audioDuration)
        guard duration > .zero else {
            throw ReverseMovieError.writeFailed
        }
        let range = CMTimeRange(start: .zero, duration: duration)
        try compositionVideo.insertTimeRange(range, of: videoTrack, at: .zero)
        try compositionAudio.insertTimeRange(range, of: audioTrack, at: .zero)
        guard let exporter = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw ReverseMovieError.writeFailed
        }
        exporter.outputURL = output
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true
        await exporter.export()
        guard exporter.status == .completed else {
            throw ReverseMovieError.writeFailed
        }
    }

    static func attachAudio(
        asset: AVAsset,
        video: URL,
        temporary: URL,
        output: URL,
        range: TimeRange
    ) async throws {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        if tracks.isEmpty {
            try move(video, to: output)
            return
        }
        let audioURL = temporary.appendingPathComponent("audio.wav")
        try await reverseAudio(
            asset: asset,
            tracks: tracks,
            range: range,
            output: audioURL
        )
        try await mux(video: video, audio: audioURL, output: output)
    }

}
