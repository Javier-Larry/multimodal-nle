import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Word caption planning")
struct WordCaptionPlannerTests {
    private func time(_ seconds: Double) -> RationalTime {
        guard let value = EditTime.time(seconds: seconds, denominator: 1000) else {
            fatalError("invalid test time")
        }
        return value
    }

    private let sampleWords: [WordTiming] = [
        WordTiming(text: "今天", startSeconds: 0.0, endSeconds: 0.4),
        WordTiming(text: "我们", startSeconds: 0.4, endSeconds: 0.9),
        WordTiming(text: "去", startSeconds: 0.9, endSeconds: 1.2),
        WordTiming(text: "拍摄", startSeconds: 1.3, endSeconds: 1.8),
        WordTiming(text: "日落", startSeconds: 1.8, endSeconds: 2.4)
    ]

    // MARK: - Planning

    @Test("planner defaults to one word per line and keeps transcript timing")
    func singleWordPlanning() {
        let options = WordCaptionOptions()
        #expect(options.maxWordsPerLine == 1)
        #expect(options.minimumDurationSeconds > 0)
        let pieces = WordCaptionPlanner.pieces(
            for: sampleWords,
            template: .pop,
            options: options
        )
        #expect(pieces.map(\.text) == ["今天", "我们", "去", "拍摄", "日落"])
        #expect(pieces.map(\.wordIndex) == [0, 1, 2, 3, 4])
        #expect(pieces.allSatisfy { $0.template == .pop })
        #expect(pieces[0].destRange.start == time(0.0))
        #expect(pieces[0].destRange.end == time(0.4))
        #expect(pieces[3].destRange.start == time(1.3))
        #expect(pieces[3].destRange.end == time(1.8))
        #expect(pieces[4].destRange.end == time(2.4))
    }

    @Test("planner groups adjacent words up to maxWordsPerLine")
    func groupedPlanning() throws {
        let options = WordCaptionOptions(maxWordsPerLine: 2)
        let pieces = WordCaptionPlanner.pieces(
            for: sampleWords,
            template: .karaoke,
            options: options
        )
        #expect(pieces.count == 3)
        #expect(pieces.map(\.text) == ["今天我们", "去拍摄", "日落"])
        #expect(pieces.map(\.wordIndex) == [0, 2, 4])
        #expect(pieces.allSatisfy { $0.template == .karaoke })
        #expect(pieces[0].destRange.start == time(0.0))
        #expect(pieces[0].destRange.end == time(0.9))
        #expect(pieces[1].destRange.start == time(0.9))
        #expect(pieces[1].destRange.end == time(1.8))
        #expect(pieces[2].destRange.start == time(1.8))
        #expect(pieces[2].destRange.end == time(2.4))

        let triples = WordCaptionPlanner.pieces(
            for: sampleWords,
            template: .bounce,
            options: WordCaptionOptions(maxWordsPerLine: 3)
        )
        #expect(triples.map(\.text) == ["今天我们去", "拍摄日落"])
        #expect(triples.map(\.wordIndex) == [0, 3])

        let ascii = WordCaptionPlanner.pieces(
            for: [
                WordTiming(text: "hello", startSeconds: 0, endSeconds: 0.3),
                WordTiming(text: "world", startSeconds: 0.3, endSeconds: 0.6)
            ],
            template: .typewriter,
            options: WordCaptionOptions(maxWordsPerLine: 2)
        )
        #expect(ascii.map(\.text) == ["hello world"])
    }

    @Test("pieces are non-empty, positive duration, sorted and non-overlapping")
    func pieceInvariants() throws {
        let words = [
            WordTiming(text: "one", startSeconds: 0.0, endSeconds: 0.7),
            WordTiming(text: "two", startSeconds: 0.5, endSeconds: 1.1),
            WordTiming(text: "three", startSeconds: 0.9, endSeconds: 0.9),
            WordTiming(text: "four", startSeconds: 1.4, endSeconds: 2.2),
            WordTiming(text: " five ", startSeconds: 2.2, endSeconds: 2.9),
            WordTiming(text: "   ", startSeconds: 3.0, endSeconds: 3.4)
        ]
        for template in WordCaptionTemplate.allCases {
            for limit in 1...4 {
                let options = WordCaptionOptions(maxWordsPerLine: limit)
                let pieces = WordCaptionPlanner.pieces(
                    for: words,
                    template: template,
                    options: options
                )
                #expect(!pieces.isEmpty)
                for piece in pieces {
                    #expect(!piece.text.isEmpty)
                    #expect(piece.destRange.duration > .zero)
                    let animation = try template.animation(for: piece.destRange.duration)
                    #expect(animation.isValid(for: piece.destRange.duration))
                }
                for (earlier, later) in zip(pieces, pieces.dropFirst()) {
                    #expect(earlier.destRange.end <= later.destRange.start)
                }
            }
        }
    }

    @Test("unsorted, overlapping and zero-length words are repaired deterministically")
    func repairDegenerateWords() {
        let words = [
            WordTiming(text: "后", startSeconds: 2.0, endSeconds: 2.5),
            WordTiming(text: "前", startSeconds: 0.0, endSeconds: 0.0),
            WordTiming(text: "中", startSeconds: 0.8, endSeconds: 0.6)
        ]
        let pieces = WordCaptionPlanner.pieces(
            for: words,
            template: .fade,
            options: WordCaptionOptions(maxWordsPerLine: 1, minimumDurationSeconds: 0.05)
        )
        #expect(pieces.map(\.text) == ["前", "中", "后"])
        #expect(pieces.map(\.wordIndex) == [1, 2, 0])
        #expect(pieces[0].destRange.start == time(0.0))
        #expect(pieces[0].destRange.end == time(0.05))
        #expect(pieces[1].destRange.start == time(0.8))
        #expect(pieces[1].destRange.end == time(0.85))
        #expect(pieces[2].destRange.start == time(2.0))
        #expect(pieces[2].destRange.end == time(2.5))

        let overlapping = WordCaptionPlanner.pieces(
            for: [
                WordTiming(text: "甲", startSeconds: 0.0, endSeconds: 1.0),
                WordTiming(text: "乙", startSeconds: 0.6, endSeconds: 1.2)
            ],
            template: .pop,
            options: WordCaptionOptions(maxWordsPerLine: 1)
        )
        #expect(overlapping.count == 2)
        #expect(overlapping[0].destRange.end == time(1.0))
        #expect(overlapping[1].destRange.start == time(1.0))
        #expect(overlapping[1].destRange.end == time(1.2))
    }

    @Test("empty and invalid input produces no pieces")
    func emptyInput() {
        #expect(WordCaptionPlanner.pieces(for: []).isEmpty)
        #expect(
            WordCaptionPlanner.pieces(for: [
                WordTiming(text: "", startSeconds: 0, endSeconds: 1),
                WordTiming(text: "   \n", startSeconds: 0, endSeconds: 1),
                WordTiming(text: "nan", startSeconds: .nan, endSeconds: 1),
                WordTiming(text: "infinite", startSeconds: 0, endSeconds: .infinity)
            ]).isEmpty
        )
        for template in WordCaptionTemplate.allCases {
            #expect(WordCaptionPlanner.pieces(for: [], template: template).isEmpty)
        }
    }

    @Test("planner clamps out-of-range grouping options")
    func optionClamping() {
        let words = [
            WordTiming(text: "a", startSeconds: 0, endSeconds: 0.1),
            WordTiming(text: "b", startSeconds: 0.1, endSeconds: 0.2),
            WordTiming(text: "c", startSeconds: 0.2, endSeconds: 0.3)
        ]
        let zeroLimit = WordCaptionPlanner.pieces(
            for: words,
            options: WordCaptionOptions(maxWordsPerLine: 0)
        )
        #expect(zeroLimit.count == 3)
        let negativeDuration = WordCaptionPlanner.pieces(
            for: [WordTiming(text: "a", startSeconds: 0.5, endSeconds: 0.5)],
            options: WordCaptionOptions(minimumDurationSeconds: -1)
        )
        #expect(negativeDuration.count == 1)
        #expect(negativeDuration[0].destRange.duration > .zero)
    }

    @Test("planner reads destination timings from a timeline transcript")
    func transcriptPlanning() {
        let trackID = TrackID()
        let clipID = ClipID()
        let words = [
            TimelineWord(
                id: "w0",
                assetID: "asset",
                trackID: trackID,
                clipID: clipID,
                segmentIndex: 0,
                wordIndex: 0,
                text: "你好",
                sourceStart: time(0.2),
                sourceEnd: time(0.6),
                destinationStart: time(0.2),
                destinationEnd: time(0.6),
                isClipped: false
            ),
            TimelineWord(
                id: "w1",
                assetID: "asset",
                trackID: trackID,
                clipID: clipID,
                segmentIndex: 0,
                wordIndex: 1,
                text: "世界",
                sourceStart: time(0.6),
                sourceEnd: time(1.1),
                destinationStart: time(0.6),
                destinationEnd: time(1.1),
                isClipped: false
            )
        ]
        let transcript = TimelineTranscript(
            sequenceID: SequenceID(),
            words: words,
            segments: []
        )
        let pieces = WordCaptionPlanner.pieces(
            for: transcript,
            template: .typewriter,
            options: WordCaptionOptions(maxWordsPerLine: 2)
        )
        #expect(pieces.count == 1)
        #expect(pieces[0].text == "你好世界")
        #expect(pieces[0].wordIndex == 0)
        #expect(pieces[0].destRange.start == time(0.2))
        #expect(pieces[0].destRange.end == time(1.1))
        #expect(pieces[0].template == .typewriter)
        #expect(pieces[0].destRange.duration == time(0.9))
    }

    @Test("captions from a single transcript can join one validated track")
    func clipBuilderTrackValidation() throws {
        let pieces = WordCaptionPlanner.pieces(
            for: [
                WordTiming(text: "一", startSeconds: 0.1, endSeconds: 0.5),
                WordTiming(text: "二", startSeconds: 0.5, endSeconds: 0.9),
                WordTiming(text: "三", startSeconds: 0.9, endSeconds: 1.3)
            ],
            template: .karaoke,
            options: WordCaptionOptions(maxWordsPerLine: 1)
        )
        let track = try WordCaptionClipBuilder.track(for: pieces)
        #expect(track.clips.count == 3)
        for clip in track.clips {
            guard let animation = clip.animation else {
                Issue.record("expected an animation on every karaoke clip")
                continue
            }
            #expect(animation.isValid(for: clip.destRange.duration))
        }
        let animation = try WordCaptionTemplate.typewriter.animation(for: time(0.5))
        #expect(animation.isValid(for: time(0.5)))
    }
}
