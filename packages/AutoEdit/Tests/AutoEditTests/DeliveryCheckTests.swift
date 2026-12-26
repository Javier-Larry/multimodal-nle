// swiftlint:disable function_body_length cyclomatic_complexity large_tuple
import AVFoundation
import CoreVideo
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

private enum DeliveryFixturePattern {
    case moving
    case black
    case still
}

private enum DeliveryFixtureError: Error {
    case setupFailed
}

private func deliveryTempDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("delivery-check-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )
    return directory
}

private func makeDeliveryVideo(
    at url: URL,
    duration: Double,
    pattern: DeliveryFixturePattern,
    width: Int = 160,
    height: Int = 120,
    fps: Int32 = 10
) async throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
    )
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
    )
    guard writer.canAdd(input) else { throw DeliveryFixtureError.setupFailed }
    writer.add(input)
    guard writer.startWriting() else {
        throw writer.error ?? DeliveryFixtureError.setupFailed
    }
    writer.startSession(atSourceTime: .zero)
    let frames = max(1, Int((duration * Double(fps)).rounded()))
    for frame in 0..<frames {
        while !input.isReadyForMoreMediaData {
            try await Task.sleep(for: .milliseconds(5))
        }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            nil,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw DeliveryFixtureError.setupFailed
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
            for row in 0..<height {
                let pointer = base.advanced(by: row * rowBytes)
                    .assumingMemoryBound(to: UInt8.self)
                for column in 0..<width {
                    let value: UInt8
                    switch pattern {
                    case .black:
                        value = 0
                    case .still:
                        value = 120
                    case .moving:
                        let wave = (column + frame * 9) % 255
                        value = UInt8(clamping: 60 + wave / 2)
                    }
                    let offset = column * 4
                    pointer[offset] = value
                    pointer[offset + 1] = value
                    pointer[offset + 2] = value
                    pointer[offset + 3] = 255
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let time = CMTime(value: Int64(frame), timescale: fps)
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw writer.error ?? DeliveryFixtureError.setupFailed
        }
    }
    input.markAsFinished()
    await withCheckedContinuation { continuation in
        writer.finishWriting { continuation.resume() }
    }
    guard writer.status == .completed else {
        throw writer.error ?? DeliveryFixtureError.setupFailed
    }
}

private func makeDeliveryTone(
    at url: URL,
    segments: [(seconds: Double, amplitude: Float, frequency: Double)]
) throws {
    try? FileManager.default.removeItem(at: url)
    let sampleRate = 44_100.0
    guard let format = AVAudioFormat(
        standardFormatWithSampleRate: sampleRate,
        channels: 1
    ) else {
        throw DeliveryFixtureError.setupFailed
    }
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let total = segments.reduce(0.0) { $0 + $1.seconds }
    let frameCount = AVAudioFrameCount(total * sampleRate)
    guard let buffer = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: frameCount
    ), let channel = buffer.floatChannelData?[0] else {
        throw DeliveryFixtureError.setupFailed
    }
    buffer.frameLength = frameCount
    var offset = 0
    for segment in segments {
        let count = Int(segment.seconds * sampleRate)
        for index in 0..<count {
            let time = Double(offset + index) / sampleRate
            channel[offset + index] = segment.amplitude
                * Float(sin(2 * .pi * segment.frequency * time))
        }
        offset += count
    }
    try file.write(from: buffer)
}

private func combineDeliveryMedia(
    video: URL,
    audio: URL,
    output: URL
) async throws {
    try? FileManager.default.removeItem(at: output)
    let composition = AVMutableComposition()
    let videoAsset = AVURLAsset(url: video)
    let audioAsset = AVURLAsset(url: audio)
    guard let videoSource = try await videoAsset.loadTracks(withMediaType: .video).first,
          let audioSource = try await audioAsset.loadTracks(withMediaType: .audio).first,
          let videoTrack = composition.addMutableTrack(
              withMediaType: .video,
              preferredTrackID: kCMPersistentTrackID_Invalid
          ),
          let audioTrack = composition.addMutableTrack(
              withMediaType: .audio,
              preferredTrackID: kCMPersistentTrackID_Invalid
          )
    else {
        throw DeliveryFixtureError.setupFailed
    }
    let videoDuration = try await videoAsset.load(.duration)
    let audioDuration = try await audioAsset.load(.duration)
    try videoTrack.insertTimeRange(
        CMTimeRange(start: .zero, duration: videoDuration),
        of: videoSource,
        at: .zero
    )
    try audioTrack.insertTimeRange(
        CMTimeRange(start: .zero, duration: CMTimeMinimum(videoDuration, audioDuration)),
        of: audioSource,
        at: .zero
    )
    guard let session = AVAssetExportSession(
        asset: composition,
        presetName: AVAssetExportPresetHighestQuality
    ) else {
        throw DeliveryFixtureError.setupFailed
    }
    session.outputURL = output
    session.outputFileType = .mov
    await withCheckedContinuation { continuation in
        session.exportAsynchronously { continuation.resume() }
    }
    guard session.status == .completed else {
        throw session.error ?? DeliveryFixtureError.setupFailed
    }
}

@Suite("Delivery check")
struct DeliveryCheckTests {
    @Test("passes a moving video and reports no-audio as a warning")
    func movingVideoPasses() async throws {
        let directory = try deliveryTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("moving.mov")
        try await makeDeliveryVideo(at: url, duration: 0.8, pattern: .moving)
        var expectations = DeliveryCheckExpectations(
            expectedDuration: try RationalTime(num: 4, den: 5),
            expectedWidth: 160,
            expectedHeight: 120,
            expectedFrameRate: try RationalTime(num: 10, den: 1)
        )
        expectations.requireAudio = false
        let report = await DeliveryCheck.check(url: url, expectations: expectations)
        #expect(report.passed, "\(report.issues)")
        #expect(report.errors.isEmpty)
        #expect(report.videoTrackCount == 1)
        #expect(report.audioTrackCount == 0)
        #expect(report.sampledFrameCount == 9)
        #expect(report.blackFrameCount == 0)
        #expect(report.width == 160)
        #expect(report.height == 120)
        #expect(report.frameRate ?? 0 == 10)
        #expect(report.warnings.contains { $0.code == "no_audio_track" })
        #expect(report.integratedLufs == nil)
    }

    @Test("hard errors catch wrong geometry, duration, frame rate, and black frames")
    func hardErrors() async throws {
        let directory = try deliveryTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let moving = directory.appendingPathComponent("moving.mov")
        try await makeDeliveryVideo(at: moving, duration: 0.8, pattern: .moving)
        let expectations = DeliveryCheckExpectations(
            expectedDuration: try RationalTime(num: 3, den: 1),
            expectedWidth: 1920,
            expectedHeight: 1080,
            expectedFrameRate: try RationalTime(num: 30, den: 1)
        )
        let mismatch = await DeliveryCheck.check(url: moving, expectations: expectations)
        #expect(!mismatch.passed)
        let codes = Set(mismatch.errors.map(\.code))
        #expect(codes.contains("duration_mismatch"))
        #expect(codes.contains("dimension_mismatch"))
        #expect(codes.contains("frame_rate_mismatch"))

        let black = directory.appendingPathComponent("black.mov")
        try await makeDeliveryVideo(at: black, duration: 0.8, pattern: .black)
        let blackReport = await DeliveryCheck.check(url: black)
        #expect(!blackReport.passed)
        #expect(blackReport.blackFrameCount == 9)
        #expect(blackReport.errors.contains { $0.code == "black_frames" })

        let still = directory.appendingPathComponent("still.mov")
        try await makeDeliveryVideo(at: still, duration: 0.8, pattern: .still)
        let stillReport = await DeliveryCheck.check(url: still)
        #expect(stillReport.passed)
        #expect(stillReport.warnings.contains { $0.code == "frozen_frames" })
    }

    @Test("measures loudness and true peak, and warns on off-target loudness")
    func loudnessAndSilence() async throws {
        let directory = try deliveryTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let video = directory.appendingPathComponent("moving.mov")
        let audio = directory.appendingPathComponent("tone.wav")
        let combined = directory.appendingPathComponent("final.mov")
        try await makeDeliveryVideo(at: video, duration: 1.2, pattern: .moving)
        try makeDeliveryTone(at: audio, segments: [
            (0.5, 0.2, 440),
            (0.7, 0.00001, 440)
        ])
        try await combineDeliveryMedia(video: video, audio: audio, output: combined)
        var expectations = DeliveryCheckExpectations(
            expectedDuration: try RationalTime(num: 6, den: 5)
        )
        expectations.targetLoudnessLufs = -10
        expectations.loudnessToleranceLu = 1
        expectations.checkSilence = true
        expectations.silenceThresholdDb = -30
        expectations.minimumSilenceSeconds = 0.4
        let report = await DeliveryCheck.check(url: combined, expectations: expectations)
        #expect(report.passed, "\(report.issues)")
        #expect(report.audioTrackCount == 1)
        let lufs = try #require(report.integratedLufs)
        #expect(lufs.isFinite)
        let peak = try #require(report.truePeakDbtp)
        #expect(peak.isFinite)
        #expect(report.warnings.contains { $0.code == "loudness_off_target" })
        #expect(report.warnings.contains { $0.code == "silence_detected" })
        let silence = try #require(report.silenceSeconds)
        #expect(silence > 0.4)
    }

    @Test("unreadable files return a hard error report")
    func unreadable() async {
        let missing = URL(fileURLWithPath: "/tmp/\(UUID().uuidString).mov")
        let report = await DeliveryCheck.check(url: missing)
        #expect(!report.passed)
        #expect(report.errors.contains { $0.code == "unreadable_media" })
        #expect(report.sampledFrameCount == 0)
    }
}

@Suite("Semantic relevance")
struct SemanticRelevanceTests {
    @Test("normalizes match cosines to the 0...1 relevance scale")
    func relevance() throws {
        let matches = [
            SemanticMatch(assetID: "a", sceneIndex: 0, start: 0, end: 2, score: 0.8),
            SemanticMatch(assetID: "b", sceneIndex: 0, start: 0, end: 2, score: 0.4)
        ]
        let result = try #require(
            SemanticRelevanceEvaluator.evaluate(query: "城市夜跑", matches: matches)
        )
        #expect(abs(result.meanCosine - 0.6) < 0.0001)
        #expect(abs(result.relevance - 0.8) < 0.0001)
        #expect(SemanticRelevanceEvaluator.evaluate(query: "x", matches: []) == nil)
        #expect(abs(SemanticRelevanceEvaluator.relevance(meanCosine: 2) - 1) < 0.0001)
        #expect(SemanticRelevanceEvaluator.relevance(meanCosine: .nan) == 0)
    }

    @Test("sidecar failures return nil instead of throwing")
    func unavailableSidecar() {
        enum Failure: Error { case offline }
        let failed = SemanticRelevanceEvaluator.evaluate(query: "q", topK: 5) { _, _ in
            throw Failure.offline
        }
        #expect(failed == nil)
        let none = SemanticRelevanceEvaluator.evaluate(query: "q", client: nil)
        #expect(none == nil)
        let match = SemanticMatch(
            assetID: "a",
            sceneIndex: 0,
            start: 0,
            end: 1,
            score: 0.5
        )
        let worked = SemanticRelevanceEvaluator.evaluate(query: "q", topK: 5) { _, _ in
            [match]
        }
        #expect(worked?.matches.count == 1)
    }
}

// swiftlint:enable function_body_length cyclomatic_complexity large_tuple
