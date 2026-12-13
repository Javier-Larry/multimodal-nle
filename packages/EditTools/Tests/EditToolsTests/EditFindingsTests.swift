import Foundation
import Testing
import TimelineCore
@testable import EditTools

@Suite("Edit findings")
struct EditFindingsTests {
        @Test("adjacent clips from one asset a moment apart are jump cuts")
    func jumpCut() throws {
        let sequence = try videoSequence([
            try shot(source: 10...12, dest: 0...2),
            try shot(source: 12.4...14, dest: 2...3.6)
        ])
        let findings = StructuralEvaluator.findings(sequence: sequence)
        #expect(findings.filter { $0.code == .jumpCut }.count == 1)

        let score = StructuralEvaluator.evaluate(
            sequence: sequence,
            context: try makeContext()
        )
        #expect(score.jumpCuts == 1)
    }

    @Test("a long removal, another asset, or a transition is not a jump cut")
    func notJumpCuts() throws {
        let far = try videoSequence([
            try shot(source: 10...12, dest: 0...2),
            try shot(source: 40...42, dest: 2...4)
        ])
        let other = try videoSequence([
            try shot(source: 10...12, dest: 0...2),
            try shot(source: 10...12, dest: 2...4, asset: AssetID())
        ])
        let dissolved = try videoSequence([
            try shot(source: 10...12, dest: 0...2, transition: true),
            try shot(source: 12.4...14, dest: 2...3.6)
        ])
        let continuous = try videoSequence([
            try shot(source: 10...12, dest: 0...2),
            try shot(source: 12...14, dest: 2...4)
        ])
        for sequence in [far, other, dissolved, continuous] {
            let score = StructuralEvaluator.evaluate(
                sequence: sequence,
                context: try makeContext()
            )
            #expect(score.jumpCuts == 0, "\(sequence)")
        }
    }

    @Test("clips separated by a gap are not adjacent")
    func gapBreaksAdjacency() throws {
        let sequence = try Sequence(
            name: "Test",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try shot(source: 10...12, dest: 0...2),
                        try shotRanges(
                            source: try secondsRange(12.4...14),
                            dest: try secondsRange(3...4.6)
                        )
                    ]
                )
            ]
        )
        let score = StructuralEvaluator.evaluate(sequence: sequence, context: try makeContext())
        #expect(score.jumpCuts == 0)
    }

    @Test("text that is unreadable, colliding, overflowing, or unsafe is reported")
    func textIssues() throws {
        let fast = try textClip("这是一条很长很长的字幕内容无法读完", dest: 0...1)
        let slow = try textClip("短字幕", dest: 0...2)
        let overlapping = try textClip("另一条", dest: 1...3)
        // L1 forbids overlap inside one track; colliding text comes from
        // different tracks that are visible at the same time.
        let sequence = try Sequence(
            name: "Test",
            tracks: [
                try Track(kind: .video, clips: [try shot(source: 0...4, dest: 0...4)]),
                try Track(kind: .video, clips: [fast]),
                try Track(kind: .video, clips: [slow]),
                try Track(kind: .video, clips: [overlapping])
            ]
        )
        let codes = StructuralEvaluator.findings(sequence: sequence).map(\.code)
        #expect(codes.contains(.textReadingSpeed))
        #expect(codes.contains(.textOverlap))
    }

    @Test("a long single line overflows the title-safe width")
    func overflow() throws {
        let content = String(repeating: "长", count: 30)
        let wide = try Sequence(
            name: "Test",
            tracks: [try Track(kind: .video, clips: [try textClip(content, dest: 0...3)])]
        )
        let findings = StructuralEvaluator.findings(sequence: wide)
        #expect(findings.map(\.code).contains(.textOverflow))

        // The same text is fine in landscape but cannot fit a portrait frame.
        let portraitText = "十个字的标题呀呀呀呀"
        let landscape = try Sequence(
            name: "Test",
            tracks: [
                try Track(kind: .video, clips: [try textClip(portraitText, dest: 0...3)])
            ]
        )
        #expect(StructuralEvaluator.findings(sequence: landscape).isEmpty)
        let portrait = StructuralEvaluator.findings(
            sequence: landscape,
            aspectRatio: 9 / 16
        )
        #expect(portrait.map(\.code).contains(.textOverflow))
    }

    @Test("text positioned outside the title-safe area is unsafe")
    func unsafeText() throws {
        let clip = try Clip(
            assetID: AssetID(),
            sourceKind: .text,
            text: ClipText(content: "标题"),
            sourceRange: range(0, 3),
            destRange: range(0, 3),
            transform: ClipTransform(positionX: 0, positionY: 0.44)
        )
        let sequence = try Sequence(
            name: "Test",
            tracks: [try Track(kind: .video, clips: [clip])]
        )
        let findings = StructuralEvaluator.findings(sequence: sequence)
        #expect(findings.map(\.code).contains(.textUnsafe))
    }

    @Test("the hook is the first cut or the first text on screen")
    func hook() throws {
        let cut = try videoSequence([
            try shot(source: 0...6, dest: 0...6),
            try shot(source: 20...26, dest: 6...12)
        ])
        let cutScore = StructuralEvaluator.evaluate(sequence: cut, context: try makeContext())
        #expect(cutScore.hookSeconds == 6)

        let titled = try Sequence(
            name: "Test",
            tracks: [
                try Track(kind: .video, clips: [try shot(source: 0...12, dest: 0...12)]),
                try Track(kind: .video, clips: [try textClip("标题", dest: 2...4)])
            ]
        )
        let titledScore = StructuralEvaluator.evaluate(
            sequence: titled,
            context: try makeContext()
        )
        #expect(titledScore.hookSeconds == 2)

        let staticShot = try videoSequence([try shot(source: 0...12, dest: 0...12)])
        let staticScore = StructuralEvaluator.evaluate(
            sequence: staticShot,
            context: try makeContext()
        )
        #expect(staticScore.hookSeconds == nil)

        let late = StructuralEvaluator.findings(
            sequence: cut,
            maximumHookSeconds: 5
        )
        #expect(late.map(\.code).contains(.lateHook))
    }

    @Test("a shot shorter than two frames is a flash frame")
    func flashFrame() throws {
        let flashEnd = try RationalTime(num: 61, den: 30)
        let flashSource = try TimeRange(
            start: time(9),
            end: RationalTime(num: 271, den: 30)
        )
        let sequence = try Sequence(
            name: "Test",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try shot(source: 0...2, dest: 0...2),
                        try shotRanges(
                            source: flashSource,
                            dest: try TimeRange(start: time(2), end: flashEnd)
                        ),
                        try shotRanges(
                            source: try TimeRange(
                                start: time(20),
                                end: RationalTime(num: 719, den: 30)
                            ),
                            dest: try TimeRange(start: flashEnd, end: time(6))
                        )
                    ]
                )
            ]
        )
        let findings = StructuralEvaluator.findings(
            sequence: sequence,
            frameRate: try time(30)
        )
        #expect(findings.map(\.code).contains(.flashFrame))
    }

    @Test("score version 2 decodes a version 1 payload")
    func decodesVersionOne() throws {
        let json = """
        {"evaluator_version":1,"technical_pass":true,"technical_issues":[],
         "beat_alignment":null,"pacing_fit":0.8,"duration_variation":0.2,
         "transition_density":0,"shot_count":2,
         "shot_durations":[{"num":1,"den":1},{"num":1,"den":1}],
         "mean_shot_duration":{"num":1,"den":1}}
        """
        let score = try JSONDecoder().decode(EditScore.self, from: Data(json.utf8))
        #expect(score.jumpCuts == 0)
        #expect(score.textIssues.isEmpty)
        #expect(score.hookSeconds == nil)
    }

    @Test("gates can reject jump cuts, text issues, and a late hook")
    func gates() throws {
        let jumpy = try videoSequence([
            try shot(source: 10...12, dest: 0...2),
            try shot(source: 12.4...14, dest: 2...3.6)
        ])
        let score = StructuralEvaluator.evaluate(sequence: jumpy, context: try makeContext())

        let legacy = EditScoreGates(
            minimumBeatAlignment: 0,
            minimumPacingFit: 0,
            requireBeatAlignment: false
        )
        #expect(legacy.failures(for: score).isEmpty)

        let strict = EditScoreGates(
            minimumBeatAlignment: 0,
            minimumPacingFit: 0,
            requireBeatAlignment: false,
            maximumJumpCuts: 0
        )
        #expect(strict.failures(for: score) == ["jump cuts 1 > 0"])

        let fastText = try Sequence(
            name: "Test",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [try textClip("这是一条很长很长的字幕内容无法读完", dest: 0...1)]
                )
            ]
        )
        let textScore = StructuralEvaluator.evaluate(
            sequence: fastText,
            context: try makeContext()
        )
        let clean = EditScoreGates(
            minimumBeatAlignment: 0,
            minimumPacingFit: 0,
            requireBeatAlignment: false,
            requireCleanText: true
        )
        #expect(clean.failures(for: textScore).map { $0.hasPrefix("text:") } == [true])
    }
}

private func makeContext() throws -> EditScoreContext {
    EditScoreContext(
        style: .energetic,
        pacing: .fastCut,
        frameRate: try time(30),
        beats: nil
    )
}

private func shot(
    source: ClosedRange<Double>,
    dest: ClosedRange<Double>,
    asset: AssetID = assetID,
    transition: Bool = false
) throws -> Clip {
    try shotRanges(
        source: try secondsRange(source),
        dest: try secondsRange(dest),
        asset: asset,
        transition: transition
    )
}

/// Seconds at millisecond resolution, which is fine for layout checks.
private func secondsRange(_ range: ClosedRange<Double>) throws -> TimeRange {
    let start = try #require(
        EditTime.time(seconds: range.lowerBound, denominator: 1000)
    )
    let end = try #require(
        EditTime.time(seconds: range.upperBound, denominator: 1000)
    )
    return try TimeRange(start: start, end: end)
}

private func shotRanges(
    source: TimeRange,
    dest: TimeRange,
    asset: AssetID = assetID,
    transition: Bool = false
) throws -> Clip {
    var transitionOut: Transition?
    if transition {
        transitionOut = try Transition(kind: .crossDissolve, duration: time(1, den: 2))
    }
    return try Clip(
        assetID: asset,
        sourceRange: source,
        destRange: dest,
        transitionOut: transitionOut
    )
}

private func textClip(_ content: String, dest: ClosedRange<Int64>) throws -> Clip {
    let clipRange = try range(dest.lowerBound, dest.upperBound)
    return try Clip(
        assetID: AssetID(),
        sourceKind: .text,
        text: ClipText(content: content, fontSize: 0.06),
        sourceRange: clipRange,
        destRange: clipRange
    )
}

private func videoSequence(_ clips: [Clip]) throws -> Sequence {
    try Sequence(
        name: "Test",
        tracks: [try Track(kind: .video, clips: clips)]
    )
}
