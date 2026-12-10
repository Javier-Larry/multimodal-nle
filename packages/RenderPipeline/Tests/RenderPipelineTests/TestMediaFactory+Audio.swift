import AVFoundation
import Foundation

extension TestMediaFactory {
    static func makeToneAudio(at url: URL, duration: Double) throws {
        try? FileManager.default.removeItem(at: url)
        let sampleRate = 44_100.0
        guard
            let format = AVAudioFormat(
                standardFormatWithSampleRate: sampleRate,
                channels: 1
            )
        else {
            throw MediaFactoryError.audioFormat
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frameCount = AVAudioFrameCount(duration * sampleRate)
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: frameCount
            ),
            let channel = buffer.floatChannelData?[0]
        else {
            throw MediaFactoryError.audioFormat
        }
        buffer.frameLength = frameCount
        for index in 0..<Int(frameCount) {
            let phase = 2 * Double.pi * 440 * Double(index) / sampleRate
            channel[index] = Float(0.2 * sin(phase))
        }
        try file.write(from: buffer)
    }

    static func combine(
        video: URL,
        audio: URL,
        into outputURL: URL
    ) async throws {
        try? FileManager.default.removeItem(at: outputURL)
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)
        let videoSource = try await videoAsset.loadTracks(withMediaType: .video).first
        let audioSource = try await audioAsset.loadTracks(withMediaType: .audio).first
        guard let videoSource, let audioSource else {
            throw MediaFactoryError.missingTrack
        }

        let videoDuration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        guard
            let videoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ),
            let audioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw MediaFactoryError.compositionTrack
        }
        try videoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: videoDuration),
            of: videoSource,
            at: .zero
        )
        try audioTrack.insertTimeRange(
            CMTimeRange(
                start: .zero,
                duration: CMTimeMinimum(videoDuration, audioDuration)
            ),
            of: audioSource,
            at: .zero
        )
        try await export(composition, to: outputURL)
    }

    static func export(
        _ composition: AVMutableComposition,
        to outputURL: URL
    ) async throws {
        guard
            let session = AVAssetExportSession(
                asset: composition,
                presetName: AVAssetExportPresetHighestQuality
            )
        else {
            throw MediaFactoryError.exportSession
        }
        session.outputURL = outputURL
        session.outputFileType = .mov
        await withCheckedContinuation { continuation in
            session.exportAsynchronously {
                continuation.resume()
            }
        }
        guard session.status == .completed else {
            throw session.error ?? MediaFactoryError.exportFailed
        }
    }
}
