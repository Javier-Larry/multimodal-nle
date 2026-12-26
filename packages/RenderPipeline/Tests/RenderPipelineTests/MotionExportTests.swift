import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Motion and audio rendering")
struct MotionExportTests {
    @Test("the plan maps timeline time through the clip rate")
    func planMapsSpeed() throws {
        let asset = AssetID()
        let speedClip = try Clip(
            assetID: asset,
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 2),
            speed: halfSecondSpeed()
        )
        let track = try Track(kind: .video, clips: [speedClip])
        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Speed", tracks: [track])
        )

        let segment = try #require(plan.videoTracks.first?.first)
        #expect(plan.duration == (try? motionRange(0, 2))?.duration)
        #expect(segment.sourceRange == (try? motionRange(0, 4)))
        #expect(segment.speed == halfSecondSpeed())
    }

    @Test("lower-layer cut points still merge a speed-scaled upper clip")
    func planMergesSpeedSlices() throws {
        let asset = AssetID()
        let top = try Clip(
            assetID: asset,
            sourceRange: motionRange(0, 4),
            destRange: motionRange(0, 2),
            speed: halfSecondSpeed()
        )
        let bottomLeft = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(0, 1),
            destRange: motionRange(0, 1)
        )
        let bottomRight = try Clip(
            assetID: AssetID(),
            sourceRange: motionRange(1, 2),
            destRange: motionRange(1, 2)
        )
        let plan = try CompositionPlan.make(
            sequence: try Sequence(
                name: "Layers",
                tracks: [
                    try Track(kind: .video, clips: [top]),
                    try Track(kind: .video, clips: [bottomLeft, bottomRight])
                ]
            )
        )

        let flat = try #require(plan.videoSegments.first)
        #expect(plan.videoSegments.count == 1)
        #expect(flat.sourceRange == (try? motionRange(0, 4)))
        #expect(flat.destRange == (try? motionRange(0, 2)))
        #expect(flat.speed == halfSecondSpeed())
    }

    @Test("a 2x clip exports a half-length file")
    @MainActor
    func exportsSpeedDuration() async throws {
        let directory = try makeExportDirectory("speed")
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(at: sourceURL, color: .red)
        let outputURL = directory.appendingPathComponent("speed.mp4")

        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(
                start: .zero,
                end: RationalTime(num: 1, den: 2)
            ),
            destRange: try TimeRange(
                start: .zero,
                end: RationalTime(num: 1, den: 4)
            ),
            speed: halfSecondSpeed()
        )
        try await renderClip(
            clip,
            name: "Speed",
            sourceURL: sourceURL,
            outputURL: outputURL
        )

        let exported = AVURLAsset(url: outputURL)
        let duration = try await exported.load(.duration)
        #expect(abs(CMTimeGetSeconds(duration) - 0.25) < 0.08)

        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.1,
            column: 80,
            row: 60
        )
        expectNear(center.red, 255, "speed center")
    }

    @Test("an opacity animation changes the exported pixels over time")
    @MainActor
    func exportsOpacityAnimation() async throws {
        let directory = try makeExportDirectory("animation")
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(at: sourceURL, color: .red)
        let outputURL = directory.appendingPathComponent("animation.mp4")

        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(
                start: .zero,
                end: RationalTime(num: 1, den: 2)
            ),
            destRange: try TimeRange(
                start: .zero,
                end: RationalTime(num: 1, den: 2)
            ),
            animation: fadeInAnimation(
                duration: RationalTime(num: 2, den: 5)
            )
        )
        try await renderClip(
            clip,
            name: "Animation",
            sourceURL: sourceURL,
            outputURL: outputURL
        )

        let early = try await exportedColor(
            url: outputURL,
            seconds: 0.02,
            column: 80,
            row: 60
        )
        let late = try await exportedColor(
            url: outputURL,
            seconds: 0.35,
            column: 80,
            row: 60
        )
        #expect(early.red < 100, "early frame should be nearly transparent")
        #expect(late.red > 150, "late frame should be nearly opaque")
    }

    @Test("audio fades are audible in the exported file")
    @MainActor
    func exportsAudioFades() async throws {
        let directory = try makeExportDirectory("audio")
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeVideoWithAudio(
            at: sourceURL,
            duration: 1
        )
        let outputURL = directory.appendingPathComponent("audio.mp4")

        let second = try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: second,
            destRange: second,
            audio: try ClipAudioSettings(
                fadeIn: RationalTime(num: 1, den: 5),
                fadeOut: RationalTime(num: 1, den: 5)
            )
        )
        try await renderClip(
            clip,
            name: "Audio",
            sourceURL: sourceURL,
            outputURL: outputURL
        )

        let audio = try await exportedAudioSamples(url: outputURL)
        #expect(!audio.samples.isEmpty)
        let head = rms(audio, from: 0.02, to: 0.08)
        let middle = rms(audio, from: 0.45, to: 0.55)
        let tail = rms(audio, from: 0.92, to: 0.98)
        #expect(middle > 0.005, "middle should carry the tone")
        #expect(head < middle * 0.6, "head \(head) should fade in under \(middle)")
        #expect(tail < middle * 0.6, "tail \(tail) should fade out under \(middle)")
    }

    private func makeExportDirectory(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-motion-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    @MainActor
    private func renderClip(
        _ clip: Clip,
        name: String,
        sourceURL: URL,
        outputURL: URL
    ) async throws {
        let sequence = try Sequence(
            name: name,
            tracks: [try Track(kind: .video, clips: [clip])]
        )
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )
        _ = try await SequenceExporter().export(
            plan: try CompositionPlan.make(sequence: sequence),
            assets: [clip.assetID: sourceURL],
            settings: settings
        )
    }

    private func fadeInAnimation(duration: RationalTime) throws -> ClipAnimation {
        try ClipAnimation(
            tracks: [
                try TransformTrack(
                    property: .opacity,
                    keyframes: [
                        try TransformKeyframe(time: .zero, value: 0),
                        try TransformKeyframe(time: duration, value: 1)
                    ]
                )
            ]
        )
    }
}

@Suite("Crossfade and audio level helpers")
struct CrossfadeAndMeterTests {
    @Test("equal-power crossfade keeps constant power at the midpoint")
    func crossfadeCurve() {
        #expect(AVCompositionBuilder.crossfadeFactor(
            localSeconds: 0,
            durationSeconds: 1,
            outgoing: nil,
            incoming: 0.4
        ) == 0)
        let midIn = AVCompositionBuilder.crossfadeFactor(
            localSeconds: 0.2,
            durationSeconds: 1,
            outgoing: nil,
            incoming: 0.4
        )
        let midOut = AVCompositionBuilder.crossfadeFactor(
            localSeconds: 0.8,
            durationSeconds: 1,
            outgoing: 0.4,
            incoming: nil
        )
        #expect(abs(midIn - 0.7071) < 0.01)
        #expect(abs(midOut - 0.7071) < 0.01)
        #expect(abs(midIn * midIn + midOut * midOut - 1) < 0.01)
        #expect(AVCompositionBuilder.crossfadeFactor(
            localSeconds: 0.2,
            durationSeconds: 1,
            outgoing: 0.4,
            incoming: nil
        ) == 1)
    }

    @Test("audio meter peaks and display scale")
    func meterPeaks() {
        let levels = AudioLevelMeter.peaks(
            left: [0.1, -0.5, 0.2],
            right: [0.25, 0.1]
        )
        #expect(levels.left == 0.5)
        #expect(levels.right == 0.25)
        #expect(levels.displayLeft > 0.8)
        #expect(AudioLevels.silent.displayLeft == 0)
    }

    @Test("exported result carries an EBU R128 loudness report")
    @MainActor
    func exportLoudnessReport() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-export-loudness-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeVideoWithAudio(at: sourceURL, duration: 0.5)
        let outputURL = directory.appendingPathComponent("output.mp4")
        let assetID = AssetID()
        let clip = try Clip(
            assetID: assetID,
            sourceRange: exportHalfSecond(),
            destRange: exportHalfSecond()
        )
        let track = try Track(kind: .video, clips: [clip])
        let plan = try CompositionPlan.make(sequence: try Sequence(name: "Loud", tracks: [track]))
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )
        let result = try await SequenceExporter().export(
            plan: plan,
            assets: [assetID: sourceURL],
            settings: settings
        )
        let loudness = try #require(result.loudness)
        #expect(loudness.integratedLoudness.isFinite)
        #expect(loudness.samplePeak.isFinite)

        let sequenceReport = try await LoudnessAnalyzer.analyze(
            plan: plan,
            assets: [assetID: sourceURL]
        )
        let report = try #require(sequenceReport)
        #expect(report.integratedLoudness.isFinite)
    }
}
