// swiftlint:disable file_length function_body_length type_body_length
import AVFoundation
import CoreVideo
import EditTools
import Foundation
import MediaTools
import RenderPipeline
import Testing
import TimelineCore

private func rt(_ num: Int64, _ den: Int64 = 1) -> RationalTime {
    (try? RationalTime(num: num, den: den)) ?? .zero
}

private func span(_ start: Int64, _ end: Int64) throws -> TimeRange {
    try TimeRange(start: rt(start), end: rt(end))
}

private func makeToneFile(
    at url: URL,
    duration: Double,
    segments: [(seconds: Double, amplitude: Float)]
) throws {
    let sampleRate = 44_100.0
    guard let format = AVAudioFormat(
        standardFormatWithSampleRate: sampleRate,
        channels: 2
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let total = segments.reduce(0.0) { $0 + $1.seconds }
    let frameCount = AVAudioFrameCount(total * sampleRate)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
          let channels = buffer.floatChannelData
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    buffer.frameLength = frameCount
    var offset = 0
    for segment in segments {
        let count = Int(segment.seconds * sampleRate)
        for index in 0..<count {
            let time = Double(offset + index) / sampleRate
            let value = segment.amplitude * Float(sin(2 * .pi * 997 * time))
            channels[0][offset + index] = value
            channels[1][offset + index] = value
        }
        offset += count
    }
    try file.write(from: buffer)
}

private func makeMovingSquareVideo(
    at url: URL,
    duration: Double = 3,
    fps: Int32 = 10
) async throws {
    let size = CGSize(width: 160, height: 120)
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 160,
            AVVideoHeightKey: 120
        ]
    )
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 160,
            kCVPixelBufferHeightKey as String: 120
        ]
    )
    writer.add(input)
    guard writer.startWriting() else {
        throw writer.error ?? CocoaError(.fileWriteUnknown)
    }
    writer.startSession(atSourceTime: .zero)
    let frames = max(1, Int(duration * Double(fps)))
    for frame in 0..<frames {
        while !input.isReadyForMoreMediaData {
            try await Task.sleep(for: .milliseconds(5))
        }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            160,
            120,
            kCVPixelFormatType_32BGRA,
            nil,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else {
            throw CocoaError(.fileWriteUnknown)
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
            for row in 0..<120 {
                let pointer = base.advanced(by: row * bytesPerRow)
                    .assumingMemoryBound(to: UInt8.self)
                for column in 0..<160 {
                    let originX = 20 + frame * 3
                    let inside = column >= originX && column < originX + 30
                        && row >= 45 && row < 75
                    let value: UInt8 = inside ? 240 : 40
                    let offset = column * 4
                    pointer[offset] = value
                    pointer[offset + 1] = value
                    pointer[offset + 2] = value
                    pointer[offset + 3] = 255
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard adaptor.append(
            buffer,
            withPresentationTime: CMTime(value: Int64(frame), timescale: fps)
        ) else {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }
    }
    input.markAsFinished()
    await withCheckedContinuation { continuation in
        writer.finishWriting { continuation.resume() }
    }
    guard writer.status == .completed else {
        throw writer.error ?? CocoaError(.fileWriteUnknown)
    }
}

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("media-tools-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true
    )
    return directory
}

private func makeProject(clip: Clip) throws -> Project {
    let track = try Track(kind: .video, clips: [clip])
    return try Project(
        frameRate: rt(30),
        sequences: [try Sequence(name: "Main", tracks: [track])]
    )
}

@MainActor
@Suite("Media tools")
struct MediaToolsTests {
    @Test("catalog covers every media tool")
    func catalog() {
        let names = Set(MediaToolCatalog.all.map(\.name))
        #expect(names == Set([
            "analyze_music_structure",
            "measure_loudness",
            "measure_audio_levels",
            "normalize_clip_loudness",
            "remove_silence",
            "track_text",
            "track_mask",
            "track_targets",
            "generate_supplemental_clip",
            "plan_creative_edit",
            "apply_creative_edit",
            "generate_3d_text",
            "apply_3d_text"
        ]))
    }

    @Test("analyze_music_structure is read-only and returns a music structure")
    func analyzeMusicStructure() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("music.wav")
        try makeToneFile(at: url, duration: 0, segments: [(4.0, 0.1)])
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 4),
            destRange: try span(0, 4)
        )
        let project = try Project(
            frameRate: rt(30),
            sequences: [
                try Sequence(name: "Main", tracks: [
                    try Track(kind: .audio, clips: [clip])
                ])
            ]
        )
        var engine = MediaToolEngine(
            project: project,
            timelineVersion: 7,
            assets: [assetID: url]
        )
        let original = engine.project
        let result = await engine.apply(
            MediaToolCall(
                tool: "analyze_music_structure",
                arguments: .object([:]),
                expectedTimelineVersion: 0
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        #expect(engine.timelineVersion == 7)
        #expect(engine.project == original)
        guard case let .object(fields)? = result.result,
              case let .number(bpm)? = fields["bpm"],
              case let .integer(count)? = fields["section_count"],
              case let .string(returnedAsset)? = fields["asset_id"],
              case let .object(structure)? = fields["structure"]
        else {
            Issue.record("missing music structure fields")
            return
        }
        #expect(returnedAsset == assetID.description)
        #expect(bpm > 0)
        #expect(count >= 1)
        #expect(structure["sections"] != nil)
        #expect(structure["phrase_boundaries"] != nil)
        let missing = await engine.apply(
            MediaToolCall(
                tool: "analyze_music_structure",
                arguments: .object(["asset_id": .string(AssetID().description)])
            )
        )
        #expect(missing.isOK == false)
        #expect(missing.error?.code == .notFound)
    }

    @Test("measures loudness and attenuates a clip toward target LUFS")
    func loudnessAndNormalize() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tone.wav")
        try makeToneFile(at: url, duration: 0, segments: [(2.0, 0.1)])
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 2),
            destRange: try span(0, 2)
        )
        let project = try makeProject(clip: clip)
        var engine = MediaToolEngine(
            project: project,
            assets: [assetID: url]
        )
        let measure = await engine.apply(
            MediaToolCall(tool: "measure_loudness", arguments: .object([
                "clip_id": .string(clip.id.description)
            ]))
        )
        #expect(measure.isOK)
        guard case let .object(fields)? = measure.result,
              case let .number(integrated)? = fields["integrated_lufs"]
        else {
            Issue.record("missing integrated_lufs")
            return
        }
        #expect(abs(integrated - -20.04) < 0.6)

        let normalize = await engine.apply(
            MediaToolCall(
                tool: "normalize_clip_loudness",
                arguments: .object([
                    "clip_id": .string(clip.id.description),
                    "target_lufs": .number(-23)
                ]),
                expectedTimelineVersion: engine.timelineVersion
            )
        )
        #expect(normalize.isOK)
        let gain = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first?.audio.gain
        )
        #expect(gain < 0.9)
        #expect(gain > 0.3)

        let boost = await engine.apply(
            MediaToolCall(
                tool: "normalize_clip_loudness",
                arguments: .object([
                    "clip_id": .string(clip.id.description),
                    "target_lufs": .number(-10)
                ]),
                expectedTimelineVersion: engine.timelineVersion
            )
        )
        #expect(boost.isOK == false)
        #expect(boost.error?.code == .invariantViolation)
    }

    @Test("measures sequence loudness through the mixed composition")
    func sequenceLoudness() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tone.wav")
        try makeToneFile(at: url, duration: 0, segments: [(2.0, 0.1)])
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 2),
            destRange: try span(0, 2)
        )
        let audioTrack = try Track(kind: .audio, clips: [clip])
        let project = try Project(
            frameRate: rt(30),
            sequences: [try Sequence(name: "Audio", tracks: [audioTrack])]
        )
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let result = await engine.apply(
            MediaToolCall(tool: "measure_loudness", arguments: .object([:]))
        )
        #expect(result.isOK)
        guard case let .object(fields)? = result.result,
              case let .number(integrated)? = fields["integrated_lufs"]
        else {
            Issue.record("missing integrated_lufs for sequence")
            return
        }
        #expect(integrated < 0)
        #expect(integrated > -40)
    }

    @Test("remove_silence ripples out quiet gaps across the sequence")
    func removeSilence() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("speech.wav")
        try makeToneFile(at: url, duration: 0, segments: [
            (1.0, 0.4),
            (1.5, 0.0001),
            (0.8, 0.4)
        ])
        let assetID = AssetID()
        let realClip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 3),
            destRange: try span(0, 3)
        )
        let project = try makeProject(clip: realClip)
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let result = await engine.apply(
            MediaToolCall(
                tool: "remove_silence",
                arguments: .object([
                    "clip_id": .string(realClip.id.description),
                    "threshold_db": .number(-30),
                    "margin": .number(0.05),
                    "minimum_silence": .number(0.2)
                ])
            )
        )
        #expect(result.isOK)
        let clips = try #require(engine.project.sequences.first?.tracks.first?.clips)
        #expect(clips.count == 2)
        let removed = try #require(
            result.result.flatMap { value -> Double? in
                if case let .object(fields) = value,
                   case let .number(seconds)? = fields["removed_seconds"] {
                    return seconds
                }
                return nil
            }
        )
        #expect(removed > 1.0)
        #expect(removed < 1.8)
    }

    @Test("track_mask writes polygon keyframes from a tracked rectangle")
    func trackMask() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("square.mov")
        try await makeMovingSquareVideo(at: url)
        let assetID = AssetID()
        let mask = try ClipMask(points: [
            try MaskPoint(x: 0.18, y: 0.35),
            try MaskPoint(x: 0.26, y: 0.35),
            try MaskPoint(x: 0.26, y: 0.52),
            try MaskPoint(x: 0.18, y: 0.52)
        ])
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 3),
            destRange: try span(0, 3),
            masks: [mask]
        )
        let project = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let result = await engine.apply(
            MediaToolCall(
                tool: "track_mask",
                arguments: .object([
                    "clip_id": .string(clip.id.description),
                    "mask_id": .string(mask.id.description),
                    "target": .object([
                        "kind": .string("rect"),
                        "x": .number(20.0 / 160.0),
                        "y": .number(45.0 / 120.0),
                        "width": .number(30.0 / 160.0),
                        "height": .number(30.0 / 120.0)
                    ]),
                    "simplify_tolerance": .number(0.001)
                ]),
                expectedTimelineVersion: 0
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let updatedMask = try #require(
            engine.project.sequences.first?.tracks.first?.clips.first?.masks.first
        )
        #expect(updatedMask.isAnimated)
        #expect(updatedMask.keyframes.count >= 3)
        if let first = updatedMask.keyframes.first,
           let last = updatedMask.keyframes.last {
            #expect(last.points[0].x > first.points[0].x + 0.3)
        }
    }

    @Test("track_text follows a rectangle and writes transform keyframes")
    func trackText() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("square.mov")
        try await makeMovingSquareVideo(at: url)
        let assetID = AssetID()
        let video = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 3),
            destRange: try span(0, 3)
        )
        let text = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: try ClipText(content: "标题"),
            sourceRange: try span(0, 3),
            destRange: try span(0, 3)
        )
        let project = try Project(
            frameRate: rt(30),
            sequences: [
                try Sequence(name: "Main", tracks: [
                    try Track(kind: .video, clips: [video]),
                    try Track(kind: .video, clips: [text])
                ])
            ]
        )
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let result = await engine.apply(
            MediaToolCall(
                tool: "track_text",
                arguments: .object([
                    "text_clip_id": .string(text.id.description),
                    "target": .object([
                        "kind": .string("rect"),
                        "x": .number(20.0 / 160.0),
                        "y": .number(45.0 / 120.0),
                        "width": .number(30.0 / 160.0),
                        "height": .number(30.0 / 120.0)
                    ])
                ])
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        let updated = try #require(
            engine.project.sequences.first?.tracks.last?.clips.first
        )
        #expect(updated.animation != nil)
        let track = try #require(updated.animation?.tracks.first { $0.property == .positionX })
        #expect(track.keyframes.count >= 3)
        #expect((track.keyframes.last?.value ?? 0) > (track.keyframes.first?.value ?? 0))
    }

    @Test("track_targets tracks two rectangles independently")
    func multiTarget() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("square.mov")
        try await makeMovingSquareVideo(at: url)
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 3),
            destRange: try span(0, 3)
        )
        let project = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let rect: JSONValue = .object([
            "kind": .string("rect"),
            "x": .number(20.0 / 160.0),
            "y": .number(45.0 / 120.0),
            "width": .number(30.0 / 160.0),
            "height": .number(30.0 / 120.0)
        ])
        let result = await engine.apply(
            MediaToolCall(
                tool: "track_targets",
                arguments: .object([
                    "clip_id": .string(clip.id.description),
                    "targets": .array([rect, rect])
                ])
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        guard case let .object(fields)? = result.result,
              case let .array(paths)? = fields["paths"]
        else {
            Issue.record("missing paths")
            return
        }
        #expect(paths.count == 2)
    }

    @Test("measure_audio_levels reports peaks for a clip asset")
    func audioLevels() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("tone.wav")
        try makeToneFile(at: url, duration: 0, segments: [(2.0, 0.1)])
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 2),
            destRange: try span(0, 2)
        )
        let project = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let result = await engine.apply(
            MediaToolCall(
                tool: "measure_audio_levels",
                arguments: .object(["clip_id": .string(clip.id.description)])
            )
        )
        #expect(result.isOK)
        guard case let .object(fields)? = result.result,
              case let .number(peak)? = fields["sample_peak_db"]
        else {
            Issue.record("missing sample_peak_db")
            return
        }
        #expect(abs(peak - -20.0) < 0.2)
    }

    @Test("track_targets returns one path per requested target")
    func trackTargets() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("square.mov")
        try await makeMovingSquareVideo(at: url)
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 3),
            destRange: try span(0, 3)
        )
        let project = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: project, assets: [assetID: url])
        let result = await engine.apply(
            MediaToolCall(
                tool: "track_targets",
                arguments: .object([
                    "clip_id": .string(clip.id.description),
                    "targets": .array([
                        .object(["kind": .string("face")]),
                        .object(["kind": .string("point"), "x": .number(0.2), "y": .number(0.5)])
                    ])
                ])
            )
        )
        #expect(result.isOK == false)
        #expect(result.error?.code == .invariantViolation)
        // Face tracking on a synthetic square yields no target, so the
        // multi-target call fails rather than returning a half result.
        let single = await engine.apply(
            MediaToolCall(
                tool: "track_targets",
                arguments: .object([
                    "clip_id": .string(clip.id.description),
                    "targets": .array([
                        .object([
                            "kind": .string("rect"),
                            "x": .number(20.0 / 160.0),
                            "y": .number(45.0 / 120.0),
                            "width": .number(30.0 / 160.0),
                            "height": .number(30.0 / 120.0)
                        ])
                    ])
                ])
            )
        )
        #expect(single.isOK)
        guard case let .object(fields)? = single.result,
              case let .array(paths)? = fields["paths"]
        else {
            Issue.record("missing paths")
            return
        }
        #expect(paths.count == 1)
    }
    @Test("generate_supplemental_clip writes a real file")
    func generateClip() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("card.mov")
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 1),
            destRange: try span(0, 1)
        )
        let project = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: project, assets: [assetID: directory.appendingPathComponent("missing.mov")])
        let result = await engine.apply(
            MediaToolCall(
                tool: "generate_supplemental_clip",
                arguments: .object([
                    "kind": .string("titleCard"),
                    "title": .string("标题"),
                    "subtitle": .string("副标题"),
                    "duration_seconds": .number(1),
                    "width": .integer(320),
                    "height": .integer(180),
                    "output_path": .string(output.path)
                ])
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        #expect(FileManager.default.fileExists(atPath: output.path))
    }

    @Test("plan_creative_edit returns scored concepts")
    func planCreative() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var engine = MediaToolEngine(project: try makeProject(clip: try Clip(
            assetID: AssetID(),
            sourceRange: try span(0, 1),
            destRange: try span(0, 1)
        )))
        let result = await engine.apply(
            MediaToolCall(
                tool: "plan_creative_edit",
                arguments: .object([
                    "topic": .string("城市夜跑"),
                    "duration_seconds": .number(6),
                    "max_concepts": .integer(6),
                    "seed": .integer(9)
                ])
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        guard case let .object(fields)? = result.result,
              case let .array(concepts)? = fields["concepts"]
        else {
            Issue.record("missing concepts")
            return
        }
        #expect(concepts.count == 6)
    }

    @Test("apply_creative_edit appends a compiled sequence and registers generated assets")
    func applyCreative() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try span(0, 1),
            destRange: try span(0, 1)
        )
        var engine = MediaToolEngine(project: try makeProject(clip: clip))
        let result = await engine.apply(
            MediaToolCall(
                tool: "apply_creative_edit",
                arguments: .object([
                    "topic": .string("城市夜跑"),
                    "duration_seconds": .number(1.5),
                    "max_concepts": .integer(1),
                    "seed": .integer(9),
                    "output_directory": .string(directory.appendingPathComponent("clips").path)
                ])
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        #expect(engine.project.sequences.count == 2)
        #expect(engine.assets.count == 5)
        guard case let .object(fields)? = result.result,
              case let .string(sequenceID)? = fields["sequence_id"]
        else {
            Issue.record("missing sequence_id")
            return
        }
        #expect(!sequenceID.isEmpty)
        #expect(engine.timelineVersion == 1)
    }

    @Test("generate_3d_text is read-only and writes a real movie")
    func generate3DText() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("neon-title.mov")
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: try span(0, 1),
            destRange: try span(0, 1)
        )
        let original = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: original, assets: [assetID: URL(fileURLWithPath: "/missing.mov")])
        let result = await engine.apply(
            MediaToolCall(
                tool: "generate_3d_text",
                arguments: .object([
                    "text": .string("霓虹标题"),
                    "style": .string("霓虹赛博科技感 推进"),
                    "duration_seconds": .number(0.4),
                    "width": .integer(160),
                    "height": .integer(90),
                    "fps": .number(5),
                    "output_path": .string(output.path)
                ]),
                expectedTimelineVersion: 99
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        #expect(FileManager.default.fileExists(atPath: output.path))
        #expect(engine.timelineVersion == 0)
        #expect(engine.project.sequences.first?.tracks.count == 1)
        guard case let .object(fields)? = result.result,
              case let .string(preset)? = fields["preset_name"],
              case let .string(material)? = fields["material"],
              case let .string(camera)? = fields["camera_move"],
              case let .integer(frames)? = fields["frame_count"]
        else {
            Issue.record("missing 3D text fields")
            return
        }
        #expect(preset == "neon")
        #expect(material == "neon")
        #expect(camera == "pushIn")
        #expect(frames == 2)
        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        #expect(tracks.count == 1)
        let duration = try await asset.load(.duration)
        #expect(abs(CMTimeGetSeconds(duration) - 0.4) < 0.12)
    }

    @Test("apply_3d_text inserts a top video track and registers the asset")
    func apply3DText() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("gold-title.mov")
        let existingAsset = AssetID()
        let clip = try Clip(
            assetID: existingAsset,
            sourceRange: try span(0, 1),
            destRange: try span(0, 1)
        )
        let original = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: original)
        let result = await engine.apply(
            MediaToolCall(
                tool: "apply_3d_text",
                arguments: .object([
                    "text": .string("城市夜跑\nGOLD"),
                    "style": .string("金色奢华"),
                    "duration_seconds": .number(0.4),
                    "width": .integer(160),
                    "height": .integer(90),
                    "fps": .number(5),
                    "start_seconds": .number(0.2),
                    "output_path": .string(output.path)
                ])
            )
        )
        #expect(result.isOK, "\(String(describing: result.error))")
        #expect(engine.timelineVersion == 1)
        #expect(engine.project.sequences.first?.tracks.count == 2)
        let tracks = try #require(engine.project.sequences.first?.tracks)
        #expect(tracks[0].kind == .video)
        #expect(tracks[0].name == "3D 标题")
        #expect(tracks[1].clips.first?.id == clip.id)
        let textClip = try #require(tracks[0].clips.first)
        #expect(textClip.assetID != existingAsset)
        let source = try TimeRange(start: .zero, end: try RationalTime(num: 2, den: 5))
        #expect(textClip.sourceRange == source)
        #expect(textClip.destRange.start == (try RationalTime(num: 1, den: 5)))
        #expect(textClip.destRange.end == (try RationalTime(num: 3, den: 5)))
        #expect(engine.assets[textClip.assetID]?.path == output.path)
        #expect(FileManager.default.fileExists(atPath: output.path))
        guard case let .object(fields)? = result.result,
              case let .string(sequenceID)? = fields["sequence_id"],
              case let .string(trackID)? = fields["track_id"],
              case let .string(clipID)? = fields["clip_id"]
        else {
            Issue.record("missing apply_3d_text ids")
            return
        }
        #expect(sequenceID == engine.project.sequences.first?.id.description)
        #expect(trackID == tracks[0].id.description)
        #expect(clipID == textClip.id.description)
    }

    @Test("apply_3d_text fails atomically on bad input, unknown sequence and version conflict")
    func apply3DTextFailures() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("should-not-exist.mov")
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try span(0, 1),
            destRange: try span(0, 1)
        )
        let original = try makeProject(clip: clip)
        var engine = MediaToolEngine(project: original)

        let empty = await engine.apply(
            MediaToolCall(
                tool: "apply_3d_text",
                arguments: .object([
                    "text": .string("   "),
                    "duration_seconds": .number(0.4),
                    "width": .integer(160),
                    "height": .integer(90),
                    "fps": .number(5),
                    "output_path": .string(output.path)
                ])
            )
        )
        #expect(empty.isOK == false)
        #expect(empty.error?.code == .invalidArgument)

        let unknownSequence = await engine.apply(
            MediaToolCall(
                tool: "apply_3d_text",
                arguments: .object([
                    "text": .string("标题"),
                    "duration_seconds": .number(0.4),
                    "sequence_id": .string(SequenceID().description),
                    "output_path": .string(output.path)
                ])
            )
        )
        #expect(unknownSequence.isOK == false)
        #expect(unknownSequence.error?.code == .notFound)

        let badMaterial = await engine.apply(
            MediaToolCall(
                tool: "apply_3d_text",
                arguments: .object([
                    "text": .string("标题"),
                    "duration_seconds": .number(0.4),
                    "material": .string("velvet"),
                    "output_path": .string(output.path)
                ])
            )
        )
        #expect(badMaterial.isOK == false)
        #expect(badMaterial.error?.code == .invalidArgument)

        let conflict = await engine.apply(
            MediaToolCall(
                tool: "apply_3d_text",
                arguments: .object([
                    "text": .string("标题"),
                    "duration_seconds": .number(0.4),
                    "output_path": .string(output.path)
                ]),
                expectedTimelineVersion: 5
            )
        )
        #expect(conflict.isOK == false)
        #expect(conflict.error?.code == .versionConflict)
        #expect(engine.timelineVersion == 0)
        #expect(engine.project.sequences.first?.tracks.count == 1)
        #expect(engine.project.sequences.first?.tracks.first?.clips.first?.id == clip.id)
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

}

// swiftlint:enable file_length function_body_length type_body_length
