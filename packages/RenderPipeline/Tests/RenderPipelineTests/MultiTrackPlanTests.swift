import Testing
import TimelineCore
@testable import RenderPipeline

@Suite("Multi-track composition plan")
struct MultiTrackPlanTests {
    @Test("the first video track wins inside its clips")
    func topTrackWins() throws {
        let top = try Track(
            kind: .video,
            clips: [clip(source: 100, dest: 0, duration: 2)]
        )
        let bottom = try Track(
            kind: .video,
            clips: [clip(source: 200, dest: 0, duration: 10)]
        )
        let sequence = try Sequence(name: "Layered", tracks: [top, bottom])

        let plan = try CompositionPlan.make(sequence: sequence)

        #expect(plan.videoSegments.count == 2)
        #expect(plan.videoSegments[0].assetID == top.clips[0].assetID)
        #expect(plan.videoSegments[0].destRange == (try range(0, 2)))
        #expect(plan.videoSegments[1].assetID == bottom.clips[0].assetID)
        #expect(plan.videoSegments[1].destRange == (try range(2, 10)))
        #expect(plan.videoSegments[1].sourceRange == (try range(202, 210)))
        #expect(plan.duration == (try range(0, 10)).end)
    }

    @Test("hidden video tracks are skipped")
    func hiddenTrackSkipped() throws {
        let top = try Track(
            kind: .video,
            isHidden: true,
            clips: [clip(source: 100, dest: 0, duration: 5)]
        )
        let bottom = try Track(
            kind: .video,
            clips: [clip(source: 200, dest: 0, duration: 5)]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Layered", tracks: [top, bottom])
        )

        #expect(plan.videoSegments.count == 1)
        #expect(plan.videoSegments[0].assetID == bottom.clips[0].assetID)
    }

    @Test("video gaps survive while the duration covers every track")
    func keepsVideoGaps() throws {
        let top = try Track(
            kind: .video,
            clips: [clip(source: 100, dest: 0, duration: 2)]
        )
        let bottom = try Track(
            kind: .video,
            clips: [clip(source: 200, dest: 5, duration: 5)]
        )
        let audio = try Track(
            kind: .audio,
            clips: [clip(source: 300, dest: 0, duration: 12)]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Layered", tracks: [top, bottom, audio])
        )

        #expect(plan.videoSegments.count == 2)
        #expect(plan.videoSegments[0].destRange == (try range(0, 2)))
        #expect(plan.videoSegments[1].destRange == (try range(5, 10)))
        #expect(plan.audioTracks.count == 1)
        #expect(plan.duration == (try range(0, 12)).end)
    }

    @Test("muted audio tracks are excluded and other tracks stay separate")
    func audioTracksRespectMute() throws {
        let first = try Track(
            kind: .audio,
            clips: [clip(source: 300, dest: 0, duration: 4)]
        )
        let muted = try Track(
            kind: .audio,
            isMuted: true,
            clips: [clip(source: 400, dest: 0, duration: 4)]
        )
        let second = try Track(
            kind: .audio,
            clips: [clip(source: 500, dest: 6, duration: 2)]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Audio", tracks: [first, muted, second])
        )

        #expect(plan.audioTracks.count == 2)
        #expect(plan.audioTracks[0][0].assetID == first.clips[0].assetID)
        #expect(plan.audioTracks[1][0].assetID == second.clips[0].assetID)
        #expect(plan.duration == (try range(0, 8)).end)
    }

    @Test("an empty sequence produces an empty plan")
    func emptySequence() throws {
        let plan = try CompositionPlan.make(sequence: try Sequence(name: "Empty"))

        #expect(plan.videoSegments.isEmpty)
        #expect(plan.audioTracks.isEmpty)
        #expect(plan.embeddedAudioTracks.isEmpty)
        #expect(plan.duration == .zero)
    }

    @Test("video clips contribute their embedded audio by default")
    func videoClipsContributeAudio() throws {
        let video = try Track(
            kind: .video,
            clips: [
                clip(source: 100, dest: 0, duration: 3),
                clip(source: 200, dest: 5, duration: 2)
            ]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Embedded", tracks: [video])
        )

        #expect(plan.embeddedAudioTracks.count == 1)
        #expect(plan.embeddedAudioTracks[0].count == 2)
        #expect(plan.embeddedAudioTracks[0][0].destRange == (try range(0, 3)))
        #expect(plan.embeddedAudioTracks[0][1].destRange == (try range(5, 7)))
    }

    @Test("muted clips and muted video tracks drop embedded audio")
    func mutedSourcesDropEmbeddedAudio() throws {
        let mixed = try Track(
            kind: .video,
            clips: [
                clip(source: 100, dest: 0, duration: 2),
                clip(source: 200, dest: 2, duration: 2, audioMode: .muted)
            ]
        )
        let mutedTrack = try Track(
            kind: .video,
            isMuted: true,
            clips: [clip(source: 300, dest: 0, duration: 2)]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Muted", tracks: [mixed, mutedTrack])
        )

        #expect(plan.embeddedAudioTracks.count == 1)
        #expect(plan.embeddedAudioTracks[0].count == 1)
        #expect(plan.embeddedAudioTracks[0][0].assetID == mixed.clips[0].assetID)
    }

    @Test("hiding a video track keeps its embedded audio")
    func hiddenTrackKeepsAudio() throws {
        let hidden = try Track(
            kind: .video,
            isHidden: true,
            clips: [clip(source: 100, dest: 0, duration: 4)]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Hidden", tracks: [hidden])
        )

        #expect(plan.videoSegments.isEmpty)
        #expect(plan.embeddedAudioTracks.count == 1)
        #expect(plan.embeddedAudioTracks[0][0].destRange == (try range(0, 4)))
    }

    @Test("adjacent segments from the same asset merge")
    func mergesAdjacentSegments() throws {
        let assetID = AssetID()
        let first = try Track(
            kind: .video,
            clips: [try Clip(assetID: assetID, sourceRange: range(100, 110), destRange: range(0, 10))]
        )
        let top = try Track(
            kind: .video,
            clips: [try Clip(assetID: assetID, sourceRange: range(100, 105), destRange: range(0, 5))]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Merged", tracks: [top, first])
        )

        #expect(plan.videoSegments.count == 1)
        #expect(plan.videoSegments[0].destRange == (try range(0, 10)))
    }

    @Test("video layers keep track order and per-clip transforms")
    func keepsLayeredVideoTracks() throws {
        let topClip = try Clip(
            assetID: AssetID(),
            sourceRange: range(0, 4),
            destRange: range(0, 4),
            transform: ClipTransform(scale: 0.5),
            blendMode: .screen
        )
        let bottomClip = try Clip(
            assetID: AssetID(),
            sourceRange: range(100, 104),
            destRange: range(0, 4)
        )
        let top = try Track(kind: .video, clips: [topClip])
        let bottom = try Track(kind: .video, clips: [bottomClip])
        let sequence = try Sequence(name: "Layers", tracks: [top, bottom])

        let plan = try CompositionPlan.make(sequence: sequence)

        #expect(plan.videoTracks.count == 2)
        #expect(plan.videoTracks[0][0].assetID == topClip.assetID)
        #expect(plan.videoTracks[1][0].assetID == bottomClip.assetID)
        #expect(plan.videoTracks[0][0].transform == ClipTransform(scale: 0.5))
        #expect(plan.videoTracks[0][0].blendMode == .screen)
    }

    @Test("hidden video tracks are not rendered as layers")
    func hiddenTrackIsNotALayer() throws {
        let hidden = try Track(
            kind: .video,
            isHidden: true,
            clips: [clip(source: 100, dest: 0, duration: 2)]
        )
        let visible = try Track(
            kind: .video,
            clips: [clip(source: 200, dest: 0, duration: 2)]
        )

        let plan = try CompositionPlan.make(
            sequence: try Sequence(name: "Hidden layer", tracks: [hidden, visible])
        )

        #expect(plan.videoTracks.count == 1)
        #expect(plan.videoTracks[0][0].assetID == visible.clips[0].assetID)
    }

    private func range(_ start: Int64, _ end: Int64) throws -> TimeRange {
        try TimeRange(
            start: RationalTime(num: start, den: 1),
            end: RationalTime(num: end, den: 1)
        )
    }

    private func clip(
        source: Int64,
        dest: Int64,
        duration: Int64,
        audioMode: ClipAudioMode = .embedded
    ) throws -> Clip {
        try Clip(
            assetID: AssetID(),
            sourceRange: range(source, source + duration),
            destRange: range(dest, dest + duration),
            audioMode: audioMode
        )
    }
}
