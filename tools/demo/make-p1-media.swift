// swiftlint:disable file_length
import AVFoundation
import CoreGraphics
import CoreText
import Foundation

/// Generates the P1 auto-edit demo media: six distinct 4 s clips and an
/// 18 s 128 BPM music bed. Run with `swift tools/demo/make-p1-media.swift <dir>`.
///
/// The media is synthetic on purpose: the demo then needs no network, no
/// licensing, and the beat grid is known exactly.

enum DemoMediaError: Error {
    case writerUnavailable
    case pixelBufferUnavailable
    case contextUnavailable
    case poolUnavailable
}

let outputDirectory = URL(
    fileURLWithPath: CommandLine.arguments.count > 1
        ? CommandLine.arguments[1]
        : "tools/.cache/p1-media"
)
try FileManager.default.createDirectory(
    at: outputDirectory,
    withIntermediateDirectories: true
)

struct Palette {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat
}

let palettes: [Palette] = [
    Palette(red: 0.10, green: 0.35, blue: 0.85),
    Palette(red: 0.85, green: 0.30, blue: 0.20),
    Palette(red: 0.15, green: 0.65, blue: 0.45),
    Palette(red: 0.98, green: 0.82, blue: 0.08),
    Palette(red: 0.45, green: 0.25, blue: 0.75),
    Palette(red: 0.20, green: 0.60, blue: 0.80)
]
let labels = ["1", "2", "3", "4", "5", "6"]

for (index, label) in labels.enumerated() {
    let url = outputDirectory.appendingPathComponent("p1-shot-\(label).mov")
    try writeClip(
        url: url,
        palette: palettes[index],
        label: label,
        phase: Double(index) * 0.7
    )
    print("wrote \(url.lastPathComponent)")
}

let musicURL = outputDirectory.appendingPathComponent("p1-music.wav")
try writeMusic(url: musicURL, bpm: 128, seconds: 18)
print("wrote \(musicURL.lastPathComponent)")

// MARK: - Video

struct FrameStyle {
    let palette: Palette
    let label: String
    let phase: Double
}

func writeClip(
    url: URL,
    palette: Palette,
    label: String,
    phase: Double
) throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let width = 1280
    let height = 720
    let frameRate: Int32 = 30
    let seconds = 4
    let settings: [String: Any] = [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height
    ]
    let (input, adaptor) = try makeInput(
        writer: writer,
        width: width,
        height: height,
        settings: settings
    )
    guard writer.startWriting() else { throw DemoMediaError.writerUnavailable }
    writer.startSession(atSourceTime: .zero)

    let totalFrames = Int(frameRate) * seconds
    for frameIndex in 0..<totalFrames {
        while !input.isReadyForMoreMediaData {
            usleep(500)
        }
        let progress = Double(frameIndex) / Double(totalFrames)
        let style = FrameStyle(palette: palette, label: label, phase: phase)
        let buffer = try drawFrame(
            adaptor: adaptor,
            width: width,
            height: height,
            style: style,
            progress: progress
        )
        let time = CMTime(value: CMTimeValue(frameIndex), timescale: frameRate)
        guard adaptor.append(buffer, withPresentationTime: time) else {
            throw DemoMediaError.writerUnavailable
        }
    }
    input.markAsFinished()
    let semaphore = DispatchSemaphore(value: 0)
    writer.finishWriting { semaphore.signal() }
    semaphore.wait()
    guard writer.status == .completed else {
        throw DemoMediaError.writerUnavailable
    }
}

func makeInput(
    writer: AVAssetWriter,
    width: Int,
    height: Int,
    settings: [String: Any]
) throws -> (input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor) {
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
    guard writer.canAdd(input) else { throw DemoMediaError.writerUnavailable }
    writer.add(input)
    return (input, adaptor)
}

func drawFrame(
    adaptor: AVAssetWriterInputPixelBufferAdaptor,
    width: Int,
    height: Int,
    style: FrameStyle,
    progress: Double
) throws -> CVPixelBuffer {
    guard let pool = adaptor.pixelBufferPool else {
        throw DemoMediaError.poolUnavailable
    }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
    guard let pixelBuffer = buffer else {
        throw DemoMediaError.pixelBufferUnavailable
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
        throw DemoMediaError.contextUnavailable
    }

    drawBackdrop(
        context: context,
        width: width,
        height: height,
        style: style,
        progress: progress
    )
    drawOrbit(
        context: context,
        width: width,
        height: height,
        style: style,
        progress: progress
    )
    drawLabel(context: context, text: style.label)
    return pixelBuffer
}

func drawBackdrop(
    context: CGContext,
    width: Int,
    height: Int,
    style: FrameStyle,
    progress: Double
) {
    let palette = style.palette
    let shade = 0.45 + 0.15 * sin(progress * .pi + style.phase)
    let widthValue = CGFloat(width)
    let heightValue = CGFloat(height)
    context.setFillColor(
        CGColor(red: palette.red * shade + 0.08,
                green: palette.green * shade + 0.05,
                blue: palette.blue * shade + 0.12,
                alpha: 1)
    )
    context.fill(CGRect(x: 0, y: 0, width: widthValue, height: heightValue))

    // Diagonal stripes give every clip a distinct, moving texture.
    context.saveGState()
    context.translateBy(x: widthValue / 2, y: heightValue / 2)
    context.rotate(by: CGFloat(progress * 1.4 + style.phase))
    context.setFillColor(
        CGColor(
            red: palette.red,
            green: palette.green,
            blue: palette.blue,
            alpha: 0.55
        )
    )
    for stripe in 0..<6 {
        let offset = CGFloat(stripe) * 140 - 420
        context.fill(CGRect(x: offset, y: -500, width: 46, height: 1000))
    }
    context.restoreGState()
}

func drawOrbit(
    context: CGContext,
    width: Int,
    height: Int,
    style: FrameStyle,
    progress: Double
) {
    let widthValue = CGFloat(width)
    let heightValue = CGFloat(height)
    let orbitRadius = min(widthValue, heightValue) * 0.28
    let angle = CGFloat(progress * 2 * .pi + style.phase)
    let circleX = widthValue / 2 + cos(angle) * orbitRadius
    let circleY = heightValue / 2 + sin(angle) * orbitRadius
    context.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.92, alpha: 0.9))
    context.fillEllipse(in: CGRect(
        x: circleX - 46,
        y: circleY - 46,
        width: 92,
        height: 92
    ))
}

func drawLabel(context: CGContext, text: String) {
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 260, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String):
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.92)
    ]
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: attributes)
    )
    context.textPosition = CGPoint(x: 70, y: 60)
    CTLineDraw(line, context)
}

// MARK: - Music

func writeMusic(url: URL, bpm: Double, seconds: Double) throws {
    let sampleRate = 44_100
    let frameCount = Int(seconds * Double(sampleRate))
    var samples = [Double](repeating: 0, count: frameCount)
    let beatPeriod = 60 / bpm
    let beatCount = Int(seconds / beatPeriod)
    for beat in 0..<beatCount {
        let start = Double(beat) * beatPeriod
        addKick(samples: &samples, start: start, sampleRate: sampleRate, gain: 0.9)
        addTick(samples: &samples, start: start, sampleRate: sampleRate, gain: 0.55)
        if beat % 4 == 2 {
            addSnare(
                samples: &samples,
                start: start + beatPeriod / 2,
                sampleRate: sampleRate,
                gain: 0.5
            )
        }
        addHat(
            samples: &samples,
            start: start + beatPeriod / 2,
            sampleRate: sampleRate,
            gain: 0.22
        )
        addBass(
            samples: &samples,
            start: start,
            length: beatPeriod,
            synth: BassSynth(sampleRate: sampleRate, gain: 0.16),
            beat: beat
        )
    }
    var pcm = [Int16](repeating: 0, count: frameCount)
    for index in samples.indices {
        let value = max(-1, min(1, samples[index]))
        pcm[index] = Int16(value * 32_000)
    }
    try writeWAV(url: url, samples: pcm, sampleRate: sampleRate)
    print("music: \(beatCount) beats, \(bpm) BPM, \(seconds) s")
}

func addKick(
    samples: inout [Double],
    start: Double,
    sampleRate: Int,
    gain: Double
) {
    let length = Int(0.14 * Double(sampleRate))
    let first = Int(start * Double(sampleRate))
    for offset in 0..<length {
        let index = first + offset
        guard index < samples.count else { break }
        let time = Double(offset) / Double(sampleRate)
        let frequency = 110 - 60 * min(1, time / 0.14)
        let envelope = exp(-time * 22)
        samples[index] += sin(2 * .pi * frequency * time) * envelope * gain
    }
}

func addTick(
    samples: inout [Double],
    start: Double,
    sampleRate: Int,
    gain: Double
) {
    let length = Int(0.02 * Double(sampleRate))
    let first = Int(start * Double(sampleRate))
    for offset in 0..<length {
        let index = first + offset
        guard index < samples.count else { break }
        let time = Double(offset) / Double(sampleRate)
        let envelope = exp(-time * 220)
        samples[index] += sin(2 * .pi * 1800 * time) * envelope * gain
    }
}

func addSnare(
    samples: inout [Double],
    start: Double,
    sampleRate: Int,
    gain: Double
) {
    let length = Int(0.09 * Double(sampleRate))
    let first = Int(start * Double(sampleRate))
    var state: UInt64 = 0x1234_5678
    for offset in 0..<length {
        let index = first + offset
        guard index < samples.count else { break }
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let noise = Double(state >> 33) / Double(UInt32.max >> 1) - 1
        let time = Double(offset) / Double(sampleRate)
        samples[index] += noise * exp(-time * 40) * gain
    }
}

func addHat(
    samples: inout [Double],
    start: Double,
    sampleRate: Int,
    gain: Double
) {
    let length = Int(0.03 * Double(sampleRate))
    let first = Int(start * Double(sampleRate))
    var state: UInt64 = 0x9E37_79B9
    for offset in 0..<length {
        let index = first + offset
        guard index < samples.count else { break }
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let noise = Double(state >> 33) / Double(UInt32.max >> 1) - 1
        let time = Double(offset) / Double(sampleRate)
        samples[index] += noise * exp(-time * 160) * gain
    }
}

struct BassSynth {
    let sampleRate: Int
    let gain: Double
}

func addBass(
    samples: inout [Double],
    start: Double,
    length: Double,
    synth: BassSynth,
    beat: Int
) {
    let notes: [Double] = [55, 55, 73.42, 65.41]
    let frequency = notes[(beat / 4) % notes.count]
    let frames = Int(length * Double(synth.sampleRate))
    let first = Int(start * Double(synth.sampleRate))
    for offset in 0..<frames {
        let index = first + offset
        guard index < samples.count else { break }
        let time = Double(offset) / Double(synth.sampleRate)
        let envelope = min(1, time * 80) * exp(-time * 3)
        samples[index] += sin(2 * .pi * frequency * time) * envelope * synth.gain
    }
}

// MARK: - WAV

func writeWAV(url: URL, samples: [Int16], sampleRate: Int) throws {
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

func appendUInt32(_ data: inout Data, _ value: UInt32) {
    var little = value.littleEndian
    withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
}

func appendUInt16(_ data: inout Data, _ value: UInt16) {
    var little = value.littleEndian
    withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
}
