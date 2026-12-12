import AVFoundation
import CoreGraphics
import CoreText
import Foundation

/// Generates the P2 narrative demo: a spoken talking-head video.
/// Run with `swift tools/demo/make-p2-media.swift <dir>`.
///
/// Speech uses the built-in macOS voice (no download). The B-roll is the P1
/// color clips, so text queries such as "蓝色" retrieve the right shots.

enum P2MediaError: Error {
    case sayFailed
    case writerUnavailable
    case poolUnavailable
    case bufferUnavailable
    case contextUnavailable
    case missingTrack
    case exportFailed(String)
}

let outputDirectory = URL(
    fileURLWithPath: CommandLine.arguments.count > 1
        ? CommandLine.arguments[1]
        : "tools/.cache/p2-media"
)
try FileManager.default.createDirectory(
    at: outputDirectory,
    withIntermediateDirectories: true
)

let speech = """
嗯，大家好，今天聊聊颜色。[[slnc 500]]\
蓝色让人冷静。[[slnc 600]]\
橙色非常有活力。[[slnc 600]]\
绿色代表自然。[[slnc 600]]\
黄色显得温暖。[[slnc 600]]\
紫色有一点神秘。[[slnc 650]]\
嗯，记住这些颜色，下次剪辑就能用上。
"""

let audioURL = outputDirectory.appendingPathComponent("p2-talk.aiff")
let presenterURL = outputDirectory.appendingPathComponent("p2-presenter.mov")
let talkURL = outputDirectory.appendingPathComponent("p2-talk.mov")

try? FileManager.default.removeItem(at: audioURL)
let say = Process()
say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
say.arguments = ["-v", "Tingting", "-o", audioURL.path, speech]
try say.run()
say.waitUntilExit()
guard say.terminationStatus == 0 else {
    throw P2MediaError.sayFailed
}
print("wrote \(audioURL.lastPathComponent)")

let audioDuration = CMTimeGetSeconds(AVURLAsset(url: audioURL).duration)
print(String(format: "speech %.2fs", audioDuration))
try writePresenter(url: presenterURL, seconds: audioDuration + 2)
print("wrote \(presenterURL.lastPathComponent)")

try mux(presenter: presenterURL, audio: audioURL, to: talkURL)
print("wrote \(talkURL.lastPathComponent)")

// MARK: - Presenter video

struct PresenterWriter {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
}

func makeWriter(url: URL, width: Int, height: Int) throws -> PresenterWriter {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
    )
    guard writer.canAdd(input) else {
        throw P2MediaError.writerUnavailable
    }
    writer.add(input)
    return PresenterWriter(writer: writer, input: input, adaptor: adaptor)
}

func writePresenter(url: URL, seconds: Double) throws {
    try? FileManager.default.removeItem(at: url)
    let width = 1280
    let height = 720
    let frameRate: Int32 = 30
    let components = try makeWriter(url: url, width: width, height: height)
    let writer = components.writer
    let input = components.input
    let adaptor = components.adaptor
    guard writer.startWriting() else {
        throw P2MediaError.writerUnavailable
    }
    writer.startSession(atSourceTime: .zero)
    let totalFrames = Int(seconds * Double(frameRate))
    for frameIndex in 0..<totalFrames {
        while !input.isReadyForMoreMediaData {
            usleep(500)
        }
        let progress = Double(frameIndex) / Double(totalFrames)
        let buffer = try drawPresenterFrame(
            adaptor: adaptor,
            width: width,
            height: height,
            progress: progress
        )
        guard adaptor.append(
            buffer,
            withPresentationTime: CMTime(
                value: CMTimeValue(frameIndex),
                timescale: frameRate
            )
        ) else {
            throw P2MediaError.writerUnavailable
        }
    }
    input.markAsFinished()
    let semaphore = DispatchSemaphore(value: 0)
    writer.finishWriting { semaphore.signal() }
    semaphore.wait()
    guard writer.status == .completed else {
        throw P2MediaError.writerUnavailable
    }
}

func drawPresenterFrame(
    adaptor: AVAssetWriterInputPixelBufferAdaptor,
    width: Int,
    height: Int,
    progress: Double
) throws -> CVPixelBuffer {
    guard let pool = adaptor.pixelBufferPool else {
        throw P2MediaError.poolUnavailable
    }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
    guard let pixelBuffer = buffer else {
        throw P2MediaError.bufferUnavailable
    }
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    guard let context = CGContext(
        data: CVPixelBufferGetBaseAddress(pixelBuffer),
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
    ) else {
        throw P2MediaError.contextUnavailable
    }
    drawBackdrop(
        context: context,
        width: CGFloat(width),
        height: CGFloat(height),
        progress: progress
    )
    drawTitle(context: context)
    drawWaveform(
        context: context,
        width: CGFloat(width),
        height: CGFloat(height),
        progress: progress
    )
    return pixelBuffer
}

func drawBackdrop(
    context: CGContext,
    width: CGFloat,
    height: CGFloat,
    progress: Double
) {
    let shade = 0.18 + 0.06 * sin(progress * .pi * 2)
    context.setFillColor(
        CGColor(red: 0.06, green: 0.08, blue: shade, alpha: 1)
    )
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(
        CGColor(red: 0.15, green: 0.35, blue: 0.65, alpha: 0.35)
    )
    let orbit = CGFloat(progress * 2 * .pi)
    context.fillEllipse(in: CGRect(
        x: width * 0.7 + cos(orbit) * 80,
        y: height * 0.55 + sin(orbit) * 40,
        width: 260,
        height: 260
    ))
}

func drawTitle(context: CGContext) {
    let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, 64, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String):
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.85)
    ]
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: "色彩笔记", attributes: attributes)
    )
    context.textPosition = CGPoint(x: 80, y: 520)
    CTLineDraw(line, context)
}

func drawWaveform(
    context: CGContext,
    width: CGFloat,
    height: CGFloat,
    progress: Double
) {
    context.setFillColor(CGColor(red: 0.95, green: 0.6, blue: 0.3, alpha: 0.75))
    let bars = 40
    for index in 0..<bars {
        let phase = Double(index) / Double(bars)
        let value = abs(sin((phase + progress) * 9.0))
        let barHeight = CGFloat(20 + value * 90)
        context.fill(CGRect(
            x: 80 + CGFloat(index) * 22,
            y: 120,
            width: 10,
            height: barHeight
        ))
    }
}

// MARK: - Mux

func mux(presenter: URL, audio: URL, to destination: URL) throws {
    try? FileManager.default.removeItem(at: destination)
    let composition = AVMutableComposition()
    let presenterAsset = AVURLAsset(url: presenter)
    let audioAsset = AVURLAsset(url: audio)
    guard let sourceVideo = presenterAsset.tracks(withMediaType: .video).first,
          let sourceAudio = audioAsset.tracks(withMediaType: .audio).first else {
        throw P2MediaError.missingTrack
    }
    let duration = audioAsset.duration
    let videoTrack = composition.addMutableTrack(
        withMediaType: .video,
        preferredTrackID: kCMPersistentTrackID_Invalid
    )
    try videoTrack?.insertTimeRange(
        CMTimeRange(start: .zero, duration: duration),
        of: sourceVideo,
        at: .zero
    )
    let audioTrack = composition.addMutableTrack(
        withMediaType: .audio,
        preferredTrackID: kCMPersistentTrackID_Invalid
    )
    try audioTrack?.insertTimeRange(
        CMTimeRange(start: .zero, duration: duration),
        of: sourceAudio,
        at: .zero
    )
    guard let exporter = AVAssetExportSession(
        asset: composition,
        presetName: AVAssetExportPresetHighestQuality
    ) else {
        throw P2MediaError.exportFailed("cannot create exporter")
    }
    exporter.outputURL = destination
    exporter.outputFileType = .mov
    let semaphore = DispatchSemaphore(value: 0)
    exporter.exportAsynchronously { semaphore.signal() }
    semaphore.wait()
    guard exporter.status == .completed else {
        let reason = exporter.error?.localizedDescription ?? "unknown"
        throw P2MediaError.exportFailed(reason)
    }
}
