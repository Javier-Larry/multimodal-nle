import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func rt(_ seconds: Double) -> RationalTime {
    (try? RationalTime(num: Int64((seconds * 600).rounded()), den: 600)) ?? .zero
}

private func sample(
    _ time: Double,
    _ centerX: Double,
    _ centerY: Double,
    width: Double = 0.1,
    height: Double = 0.1,
    lost: Bool = false
) -> TrackingSample {
    TrackingSample(
        time: time,
        centerX: centerX,
        centerY: centerY,
        width: width,
        height: height,
        confidence: lost ? 0 : 1,
        isLost: lost
    )
}

@Suite("Text tracker keyframes")
struct TextTrackingTests {
    private let clip = try? TimeRange(start: .zero, end: RationalTime(num: 2, den: 1))

    @Test("moves text by the tracked delta from the authored transform")
    func movesWithSubject() throws {
        let samples = [
            sample(0, 0.25, 0.4),
            sample(1, 0.5, 0.5),
            sample(2, 0.75, 0.6)
        ]
        let timing = TextTrackingTiming(
            clipDuration: try RationalTime(num: 2, den: 1)
        )
        let base = ClipTransform(positionX: 0.1, positionY: -0.3)
        let result = try TextTracker.animation(
            samples: samples,
            timing: timing,
            baseTransform: base,
            options: TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0)
        )

        #expect(result.keyframeCount == 3)
        #expect(result.trackedSamples == 3)
        #expect(result.lostSamples == 0)
        let start = result.animation.transform(base: base, at: .zero)
        #expect(abs(start.positionX - 0.1) < 1e-9)
        #expect(abs(start.positionY + 0.3) < 1e-9)
        let middle = result.animation.transform(base: base, at: rt(1))
        #expect(abs(middle.positionX - 0.35) < 1e-9)
        #expect(abs(middle.positionY + 0.2) < 1e-9)
        let end = result.animation.transform(base: base, at: rt(2))
        #expect(abs(end.positionX - 0.6) < 1e-9)
        #expect(abs(end.positionY + 0.1) < 1e-9)
        #expect(result.animation.tracks.contains { $0.property == .scale } == false)
    }

    @Test("follows tracked box height with blend and clamp")
    func followScale() throws {
        let samples = [
            sample(0, 0.5, 0.5, height: 0.1),
            sample(1, 0.5, 0.5, height: 0.2),
            sample(2, 0.5, 0.5, height: 0.02)
        ]
        let options = TextTrackingOptions(
            smoothingRadius: 0,
            simplifyTolerance: 0,
            followScale: 0.5,
            maxScaleRatio: 1.5
        )
        let result = try TextTracker.animation(
            samples: samples,
            timing: TextTrackingTiming(clipDuration: try RationalTime(num: 2, den: 1)),
            baseTransform: ClipTransform(scale: 2),
            options: options
        )
        let start = result.animation.transform(base: ClipTransform(scale: 2), at: .zero)
        #expect(abs(start.scale - 2) < 1e-9)
        // 2x height clamps to 1.5x, blended halfway, times base 2 => 2.5.
        let grown = result.animation.transform(base: ClipTransform(scale: 2), at: rt(1))
        #expect(abs(grown.scale - 2.5) < 1e-9)
        // 0.2x height clamps to 1/1.5, blended halfway, times base 2.
        let shrunk = result.animation.transform(base: ClipTransform(scale: 2), at: rt(2))
        let expected = 2 * (1 + (1 / 1.5 - 1) * 0.5)
        #expect(abs(shrunk.scale - expected) < 1e-9)
    }

    @Test("holds the last position across lost samples")
    func holdsLostSamples() throws {
        let samples = [
            sample(0, 0.2, 0.5, lost: false),
            TrackingSample(
                time: 1,
                centerX: 0.2,
                centerY: 0.5,
                width: 0.1,
                height: 0.1,
                confidence: 0,
                isLost: true
            ),
            sample(2, 0.6, 0.5)
        ]
        let timing = TextTrackingTiming(clipDuration: try RationalTime(num: 2, den: 1))
        let options = TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0)
        let result = try TextTracker.animation(samples: samples, timing: timing, options: options)

        #expect(result.keyframeCount == 3)
        #expect(result.lostSamples == 1)
        let held = result.animation.transform(base: .identity, at: rt(1))
        #expect(abs(held.positionX - 0) < 1e-9)
        let end = result.animation.transform(base: .identity, at: rt(2))
        #expect(abs(end.positionX - 0.4) < 1e-9)
    }

    @Test("maps source time through speed and destination offset")
    func mapsTiming() throws {
        let samples = [
            sample(1, 0.2, 0.5),
            sample(3, 0.6, 0.5),
            sample(10, 0.9, 0.5)
        ]
        let timing = TextTrackingTiming(
            sourceStart: try RationalTime(num: 1, den: 1),
            destinationOffset: rt(0.5),
            clipDuration: try RationalTime(num: 3, den: 1),
            speed: 2
        )
        let base = ClipTransform(positionX: 0.2)
        let options = TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0)
        let result = try TextTracker.animation(
            samples: samples,
            timing: timing,
            baseTransform: base,
            options: options
        )

        #expect(result.keyframeCount == 2)
        let before = result.animation.transform(base: base, at: rt(0.4))
        #expect(abs(before.positionX - 0.2) < 1e-9)
        let start = result.animation.transform(base: base, at: rt(0.5))
        #expect(abs(start.positionX - 0.2) < 1e-9)
        // Source t=3 maps to destination 0.5 + 2/2 = 1.5.
        let after = result.animation.transform(base: base, at: rt(1.5))
        #expect(abs(after.positionX - 0.6) < 1e-9)
    }

    @Test("simplification removes collinear keyframes within tolerance")
    func simplifiesLinearTrack() throws {
        let samples = (0...10).map { index in
            sample(Double(index) * 0.1, 0.1 + Double(index) * 0.05, 0.5)
        }
        let timing = TextTrackingTiming(clipDuration: try RationalTime(num: 1, den: 1))
        let kept = try TextTracker.animation(
            samples: samples,
            timing: timing,
            options: TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0.001)
        )
        let full = try TextTracker.animation(
            samples: samples,
            timing: timing,
            options: TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0)
        )

        #expect(full.keyframeCount == 11)
        #expect(kept.keyframeCount == 2)
        let mid = kept.animation.transform(base: .identity, at: rt(0.5))
        #expect(abs(mid.positionX - (0.1 + 5 * 0.05 - 0.1)) < 1e-6)
    }

    @Test("keeps non-position tracks and replaces old position tracks")
    func mergesExistingAnimation() throws {
        let existing = try ClipAnimation(tracks: [
            try TransformTrack(
                property: .opacity,
                keyframes: [
                    try TransformKeyframe(time: .zero, value: 0),
                    try TransformKeyframe(time: rt(1), value: 1)
                ]
            ),
            try TransformTrack(
                property: .positionX,
                keyframes: [try TransformKeyframe(time: .zero, value: 0.9)]
            )
        ])
        let options = TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0)
        let result = try TextTracker.animation(
            samples: [sample(0, 0.2, 0.5), sample(1, 0.5, 0.5)],
            timing: TextTrackingTiming(clipDuration: try RationalTime(num: 1, den: 1)),
            existing: existing,
            options: options
        )

        #expect(result.animation.tracks.count == 3)
        let opacity = result.animation.tracks.first { $0.property == .opacity }
        #expect(opacity?.keyframes.count == 2)
        let position = result.animation.transform(base: .identity, at: rt(1))
        #expect(abs(position.positionX - 0.3) < 1e-9)
        #expect(abs(position.opacity - 1) < 1e-9)
    }

    @Test("rejects empty samples, bad timing, and bad options")
    func rejectsInvalidInput() throws {
        let timing = TextTrackingTiming(clipDuration: try RationalTime(num: 2, den: 1))
        #expect(throws: TextTrackingError.noValidSamples) {
            _ = try TextTracker.animation(
                samples: [sample(0, 0.5, 0.5, lost: true)],
                timing: timing
            )
        }
        #expect(throws: TextTrackingError.invalidTiming) {
            _ = try TextTracker.animation(
                samples: [sample(0, 0.5, 0.5)],
                timing: TextTrackingTiming(
                    clipDuration: try RationalTime(num: 2, den: 1),
                    speed: 0
                )
            )
        }
        #expect(throws: TextTrackingError.invalidOptions) {
            _ = try TextTracker.animation(
                samples: [sample(0, 0.5, 0.5)],
                timing: timing,
                options: TextTrackingOptions(followScale: 2)
            )
        }
    }

    @Test("never writes keyframes past the clip duration")
    func clampsToDuration() throws {
        let samples = [
            sample(0, 0.2, 0.5),
            sample(2.5, 0.8, 0.5)
        ]
        let timing = TextTrackingTiming(clipDuration: try RationalTime(num: 2, den: 1))
        let options = TextTrackingOptions(smoothingRadius: 0, simplifyTolerance: 0)
        let result = try TextTracker.animation(samples: samples, timing: timing, options: options)

        #expect(result.animation.isValid(for: try RationalTime(num: 2, den: 1)))
        #expect(result.keyframeCount == 1)
    }
}

@Suite("Text tracking target resolver")
struct TextTrackingTargetResolverTests {
    private func clip(
        _ assetID: AssetID,
        kind: ClipSourceKind,
        source: (Double, Double),
        dest: (Double, Double)
    ) throws -> Clip {
        try Clip(
            assetID: assetID,
            sourceKind: kind,
            text: kind == .text ? try ClipText(content: "标题") : nil,
            sourceRange: try TimeRange(start: rt(source.0), end: rt(source.1)),
            destRange: try TimeRange(start: rt(dest.0), end: rt(dest.1))
        )
    }

    @Test("picks the video clip with the largest overlap and maps speed")
    func picksLargestOverlap() throws {
        let textAsset = AssetID()
        let shortAsset = AssetID()
        let longAsset = AssetID()
        let text = try clip(
            textAsset,
            kind: .text,
            source: (0, 3),
            dest: (1, 4)
        )
        let short = try clip(
            shortAsset,
            kind: .video,
            source: (0, 1),
            dest: (1, 2)
        )
        // 2x speed: 4s of source occupies 2s on the timeline.
        let fast = try Clip(
            assetID: longAsset,
            sourceKind: .video,
            sourceRange: try TimeRange(start: rt(0), end: rt(4)),
            destRange: try TimeRange(start: rt(1), end: rt(3)),
            speed: try ClipSpeed(num: 2, den: 1)
        )
        let tracks = [
            try Track(kind: .video, clips: [text]),
            try Track(kind: .video, clips: [short]),
            try Track(kind: .video, clips: [fast])
        ]
        let target = try #require(
            TextTrackingTargetResolver.resolve(
                textClipID: text.id,
                tracks: tracks,
                availableAssetIDs: [shortAsset, longAsset]
            )
        )

        #expect(target.videoClipID == fast.id)
        #expect(target.sourceRange.start == rt(0))
        #expect(target.sourceRange.end == rt(4))
        #expect(target.destinationOffset == .zero)
        #expect(target.clipDuration == rt(3))
        #expect(target.speed == 2)
        #expect(target.timing.sourceStart == rt(0))
    }

    @Test("maps partial overlap to the right source window")
    func mapsPartialOverlap() throws {
        let textAsset = AssetID()
        let videoAsset = AssetID()
        let text = try clip(textAsset, kind: .text, source: (0, 4), dest: (1, 5))
        // 2x speed clip occupying timeline 0..3 from source 0..6.
        let video = try Clip(
            assetID: videoAsset,
            sourceKind: .video,
            sourceRange: try TimeRange(start: rt(0), end: rt(6)),
            destRange: try TimeRange(start: rt(0), end: rt(3)),
            speed: try ClipSpeed(num: 2, den: 1)
        )
        let tracks = [
            try Track(kind: .video, clips: [text]),
            try Track(kind: .video, clips: [video])
        ]
        let target = try #require(
            TextTrackingTargetResolver.resolve(
                textClipID: text.id,
                tracks: tracks,
                availableAssetIDs: [videoAsset]
            )
        )

        // Overlap is dest 1..3; at 2x speed that is source 2..6.
        #expect(target.sourceRange.start == rt(2))
        #expect(target.sourceRange.end == rt(6))
        #expect(target.destinationOffset == .zero)
        #expect(target.clipDuration == rt(4))
        #expect(target.speed == 2)
    }

    @Test("returns nil without a text clip or an overlapping video")
    func returnsNilCases() throws {
        let asset = AssetID()
        let text = try clip(asset, kind: .text, source: (0, 2), dest: (0, 2))
        let video = try clip(asset, kind: .video, source: (0, 2), dest: (3, 5))
        let tracks = [
            try Track(kind: .video, clips: [text]),
            try Track(kind: .video, clips: [video])
        ]
        #expect(
            TextTrackingTargetResolver.resolve(
                textClipID: text.id,
                tracks: tracks,
                availableAssetIDs: [asset]
            ) == nil
        )
        #expect(
            TextTrackingTargetResolver.resolve(
                textClipID: video.id,
                tracks: tracks,
                availableAssetIDs: [asset]
            ) == nil
        )
    }
}
