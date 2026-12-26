// swiftlint:disable identifier_name
import Foundation
import Testing
import TimelineCore

private func maskPoint(_ x: Double, _ y: Double) throws -> MaskPoint {
    try MaskPoint(x: x, y: y)
}

private func squareMask(offset: Double) throws -> [MaskPoint] {
    [
        try maskPoint(offset, 0.2),
        try maskPoint(offset + 0.3, 0.2),
        try maskPoint(offset + 0.3, 0.8),
        try maskPoint(offset, 0.8)
    ]
}

@Suite("Clip mask keyframes")
struct ClipMaskKeyframeTests {
    @Test("validates keyframe vertex count and increasing times")
    func validates() throws {
        let base = try squareMask(offset: 0)
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(
                points: base,
                keyframes: [
                    try MaskKeyframe(
                        time: .zero,
                        points: [
                            try maskPoint(0, 0),
                            try maskPoint(0.5, 0),
                            try maskPoint(0.5, 0.5)
                        ]
                    )
                ]
            )
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try MaskKeyframe(
                time: try RationalTime(num: -1, den: 1),
                points: base
            )
        }
        #expect(throws: TimelineModelError.invalidMask) {
            _ = try ClipMask(
                points: base,
                keyframes: [
                    try MaskKeyframe(time: .zero, points: base),
                    try MaskKeyframe(time: .zero, points: base)
                ]
            )
        }
    }

    @Test("interpolates polygon vertices between keyframes")
    func interpolates() throws {
        let base = try squareMask(offset: 0)
        let mask = try ClipMask(
            points: base,
            keyframes: [
                try MaskKeyframe(time: .zero, points: base),
                try MaskKeyframe(time: try RationalTime(num: 2, den: 1), points: try squareMask(offset: 0.5))
            ]
        )
        let start = mask.points(at: .zero, duration: try RationalTime(num: 2, den: 1))
        #expect(abs(start[0].x - 0) < 1e-9)
        let middle = mask.points(at: try RationalTime(num: 1, den: 1), duration: try RationalTime(num: 2, den: 1))
        #expect(abs(middle[0].x - 0.25) < 1e-9)
        let end = mask.points(at: try RationalTime(num: 3, den: 1), duration: try RationalTime(num: 2, den: 1))
        #expect(abs(end[0].x - 0.5) < 1e-9)
    }

    @Test("split windows mask keyframes and keeps evaluated positions")
    func splitWindows() throws {
        let base = try squareMask(offset: 0)
        let mask = try ClipMask(
            points: base,
            keyframes: [
                try MaskKeyframe(time: .zero, points: base),
                try MaskKeyframe(time: try RationalTime(num: 2, den: 1), points: try squareMask(offset: 0.4)),
                try MaskKeyframe(time: try RationalTime(num: 4, den: 1), points: try squareMask(offset: 0.6))
            ]
        )
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: .zero, end: RationalTime(num: 4, den: 1)),
            destRange: try TimeRange(start: .zero, end: RationalTime(num: 4, den: 1)),
            masks: [mask]
        )
        let track = try Track(kind: .video, clips: [clip])
        let project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [try Sequence(name: "Mask", tracks: [track])]
        )
        let split = try project.splittingClip(
            clip.id,
            at: try RationalTime(num: 1, den: 1)
        )
        let clips = try #require(split.sequences.first?.tracks.first?.clips)
        #expect(clips.count == 2)
        let left = try #require(clips[0].masks.first)
        let right = try #require(clips[1].masks.first)
        #expect(left.isAnimated)
        #expect(right.isAnimated)
        let two = try RationalTime(num: 2, den: 1)
        let one = try RationalTime(num: 1, den: 1)
        let leftAtHalf = left.points(at: try RationalTime(num: 1, den: 2), duration: one)
        let originalAtHalf = mask.points(at: try RationalTime(num: 1, den: 2), duration: try RationalTime(num: 4, den: 1))
        #expect(abs(leftAtHalf[0].x - originalAtHalf[0].x) < 1e-6)
        // Right clip starts at original t=1; local t=1 equals original t=2.
        let rightAtOne = right.points(at: one, duration: try RationalTime(num: 3, den: 1))
        let originalAtTwo = mask.points(at: two, duration: try RationalTime(num: 4, den: 1))
        #expect(abs(rightAtOne[0].x - originalAtTwo[0].x) < 1e-6)
    }

    @Test("mask keyframes survive JSON round-trip and are omitted when static")
    func jsonRoundTrip() throws {
        let base = try squareMask(offset: 0)
        let staticMask = try ClipMask(points: base)
        let staticJSON = try JSONEncoder().encode(staticMask)
        let staticText = try #require(String(data: staticJSON, encoding: .utf8))
        #expect(staticText.contains("keyframes") == false)

        let animated = try ClipMask(
            points: base,
            keyframes: [
                try MaskKeyframe(time: .zero, points: base),
                try MaskKeyframe(time: try RationalTime(num: 1, den: 1), points: try squareMask(offset: 0.2))
            ]
        )
        let data = try JSONEncoder().encode(animated)
        let decoded = try JSONDecoder().decode(ClipMask.self, from: data)
        #expect(decoded == animated)
    }
}

// swiftlint:enable identifier_name

@Suite("Mask keyframes project setter and multi-range ripple")
struct MaskSetterAndRippleTests {
    private func makeRectMask() throws -> ClipMask {
        try ClipMask(
            points: [
                try maskPoint(0.1, 0.1),
                try maskPoint(0.4, 0.1),
                try maskPoint(0.4, 0.4),
                try maskPoint(0.1, 0.4)
            ]
        )
    }

    @Test("setting mask keyframes updates only the targeted mask")
    func setsMaskKeyframes() throws {
        let mask = try makeRectMask()
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: .zero, end: RationalTime(num: 4, den: 1)),
            destRange: try TimeRange(start: .zero, end: RationalTime(num: 4, den: 1)),
            masks: [mask]
        )
        let track = try Track(kind: .video, clips: [clip])
        var project = try Project(
            frameRate: rt(30),
            sequences: [try Sequence(name: "M", tracks: [track])]
        )
        let keyframes = [
            try MaskKeyframe(time: .zero, points: mask.points),
            try MaskKeyframe(
                time: try RationalTime(num: 2, den: 1),
                points: mask.points.map {
                    try MaskPoint(
                        x: min($0.x + 0.2, 1),
                        y: $0.y,
                        inHandle: $0.inHandle,
                        outHandle: $0.outHandle
                    )
                }
            )
        ]
        project = try project.settingClipMaskKeyframes(
            clip.id,
            maskID: mask.id,
            keyframes: keyframes
        )
        #expect(project.sequences[0].tracks[0].clips[0].masks[0].keyframes.count == 2)
        #expect(throws: TimelineEditError.invalidClip(.invalidMask)) {
            _ = try project.settingClipMaskKeyframes(
                clip.id,
                maskID: MaskID(),
                keyframes: keyframes
            )
        }
    }

    @Test("speed remapping scales mask keyframe times")
    func speedMapsMaskKeyframes() throws {
        let mask = try makeRectMask()
        let clip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: .zero, end: RationalTime(num: 4, den: 1)),
            destRange: try TimeRange(start: .zero, end: RationalTime(num: 4, den: 1)),
            masks: [ClipMask(
                id: mask.id,
                points: mask.points,
                keyframes: [
                    try MaskKeyframe(time: .zero, points: mask.points),
                    try MaskKeyframe(time: try RationalTime(num: 2, den: 1), points: mask.points)
                ]
            )]
        )
        let track = try Track(kind: .video, clips: [clip])
        let project = try Project(
            frameRate: rt(30),
            sequences: [try Sequence(name: "M", tracks: [track])]
        )
        let faster = try project.settingClipSpeed(
            clip.id,
            to: try ClipSpeed(num: 2, den: 1)
        )
        let updated = faster.sequences[0].tracks[0].clips[0]
        #expect(updated.destRange.duration == rt(2))
        let lastTime = try #require(updated.masks[0].keyframes.last?.time)
        #expect(lastTime == rt(1))
    }

    @Test("multi-range ripple removes ranges from every track and rejects locked tracks")
    func multiRangeRipple() throws {
        let videoClip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: .zero, end: RationalTime(num: 10, den: 1)),
            destRange: try TimeRange(start: .zero, end: RationalTime(num: 10, den: 1))
        )
        let audioClip = try Clip(
            assetID: AssetID(),
            sourceRange: try TimeRange(start: .zero, end: RationalTime(num: 10, den: 1)),
            destRange: try TimeRange(start: .zero, end: RationalTime(num: 10, den: 1))
        )
        let video = try Track(kind: .video, clips: [videoClip])
        let audio = try Track(kind: .audio, clips: [audioClip])
        let sequence = try Sequence(name: "R", tracks: [video, audio])
        let project = try Project(frameRate: rt(30), sequences: [sequence])
        let ranges = [
            try TimeRange(start: RationalTime(num: 2, den: 1), end: RationalTime(num: 4, den: 1)),
            try TimeRange(start: RationalTime(num: 6, den: 1), end: RationalTime(num: 7, den: 1))
        ]
        let updated = try project.rippleDeletingRanges(ranges, in: sequence.id)
        for track in updated.sequences[0].tracks {
            #expect(track.clips.count == 3)
            #expect(track.clips.last?.destRange.end == rt(7))
        }
        #expect(throws: TimelineEditError.emptyRange) {
            _ = try project.rippleDeletingRanges([], in: sequence.id)
        }
        let lockedTrack = try Track(kind: .video, isLocked: true, clips: [videoClip])
        let lockedProject = try Project(
            frameRate: rt(30),
            sequences: [try Sequence(name: "L", tracks: [lockedTrack])]
        )
        #expect(throws: TimelineEditError.trackLocked(lockedTrack.id)) {
            _ = try lockedProject.rippleDeletingRanges(ranges, in: lockedTrack.id == video.id ? sequence.id : lockedProject.sequences[0].id)
        }
    }
}
