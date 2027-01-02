import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Word-by-word caption templates")
struct WordCaptionTemplateTests {
    private func time(_ seconds: Double) -> RationalTime {
        guard let value = EditTime.time(seconds: seconds, denominator: 1000) else {
            fatalError("invalid test time")
        }
        return value
    }

    private func allowedValues(for property: ClipTransformProperty) -> ClosedRange<Double> {
        switch property {
        case .opacity:
            return 0...1
        case .scale:
            return 0.5...2
        case .positionX, .positionY:
            return -0.25...0.25
        case .rotationDegrees:
            return -45...45
        }
    }

    private func assertValidAnimation(
        _ animation: ClipAnimation,
        duration: RationalTime,
        template: WordCaptionTemplate
    ) {
        #expect(animation.isValid(for: duration), "\(template.rawValue) failed validity")
        #expect(!animation.tracks.isEmpty, "\(template.rawValue) produced no tracks")
        for track in animation.tracks {
            guard let first = track.keyframes.first, let last = track.keyframes.last else {
                Issue.record("\(template.rawValue) track \(track.property.rawValue) is empty")
                continue
            }
            #expect(first.time == .zero, "\(template.rawValue) must start at zero")
            #expect(last.time == duration, "\(template.rawValue) must end on duration")
            for (earlier, later) in zip(track.keyframes, track.keyframes.dropFirst()) {
                #expect(
                    earlier.time < later.time,
                    "\(template.rawValue) keyframes must strictly increase"
                )
            }
            let range = allowedValues(for: track.property)
            for keyframe in track.keyframes {
                #expect(
                    range.contains(keyframe.value),
                    "\(template.rawValue) \(track.property.rawValue) value \(keyframe.value) out of range"
                )
            }
        }
    }

    private let sampleWords: [WordTiming] = [
        WordTiming(text: "今天", startSeconds: 0.0, endSeconds: 0.4),
        WordTiming(text: "我们", startSeconds: 0.4, endSeconds: 0.9),
        WordTiming(text: "去", startSeconds: 0.9, endSeconds: 1.2),
        WordTiming(text: "拍摄", startSeconds: 1.3, endSeconds: 1.8),
        WordTiming(text: "日落", startSeconds: 1.8, endSeconds: 2.4)
    ]

    // MARK: - Templates and animations

    @Test("all five templates are codable and have display names")
    func templateCatalog() throws {
        #expect(
            WordCaptionTemplate.allCases
                == [.pop, .typewriter, .karaoke, .bounce, .fade]
        )
        for template in WordCaptionTemplate.allCases {
            #expect(!template.displayName.isEmpty)
            let data = try JSONEncoder().encode(template)
            #expect(try JSONDecoder().decode(WordCaptionTemplate.self, from: data) == template)
            let raw = Data("\"\(template.rawValue)\"".utf8)
            #expect(try JSONDecoder().decode(WordCaptionTemplate.self, from: raw) == template)
        }
    }

    @Test("every template produces a valid animation ending on the exact duration")
    func everyTemplateIsValid() throws {
        // A 60 fps frame duration forces non-decimal rational arithmetic.
        let frameDuration = try RationalTime(num: 1001, den: 60000)
        let durations = [time(0.04), time(1.5), time(7.25), frameDuration]
        for template in WordCaptionTemplate.allCases {
            for duration in durations {
                let animation = try template.animation(for: duration)
                assertValidAnimation(animation, duration: duration, template: template)
            }
        }
    }

    @Test("templates expose distinct transform tracks")
    func templateTrackShapes() throws {
        let duration = time(1)
        let pop = Set(try WordCaptionTemplate.pop.animation(for: duration).tracks.map(\.property))
        let typewriter = Set(
            try WordCaptionTemplate.typewriter.animation(for: duration).tracks.map(\.property)
        )
        let karaoke = Set(
            try WordCaptionTemplate.karaoke.animation(for: duration).tracks.map(\.property)
        )
        let bounce = Set(
            try WordCaptionTemplate.bounce.animation(for: duration).tracks.map(\.property)
        )
        let fade = Set(try WordCaptionTemplate.fade.animation(for: duration).tracks.map(\.property))

        #expect(pop == [.scale, .opacity])
        #expect(typewriter == [.positionX, .opacity])
        #expect(karaoke == [.scale, .opacity])
        #expect(bounce == [.positionY, .scale, .opacity])
        #expect(fade == [.opacity])
        // Pop and karaoke share track properties but start from different values.
        let popScale = try WordCaptionTemplate.pop.animation(for: duration)
            .tracks.first { $0.property == .scale }?.keyframes.first?.value
        let karaokeScale = try WordCaptionTemplate.karaoke.animation(for: duration)
            .tracks.first { $0.property == .scale }?.keyframes.first?.value
        #expect(popScale == 0.82)
        #expect(karaokeScale == 1.08)
    }

    // MARK: - Clip building

    @Test("clip builder produces text clips through TimelineCore validation")
    func clipBuilder() throws {
        let highlight = try ClipColorRGB(red: 1, green: 0.9, blue: 2.0 / 3.0)
        let box = try ClipColorRGB(red: 0, green: 0, blue: 0)
        let style = SubtitleStyle(
            fontSize: 0.08,
            color: highlight,
            alignment: .center,
            strokeWidth: 0.02,
            strokeColor: .black,
            backgroundColor: box,
            backgroundOpacity: 0.4,
            positionY: 0.34
        )
        let pieces = WordCaptionPlanner.pieces(
            for: sampleWords,
            template: .bounce,
            options: WordCaptionOptions(maxWordsPerLine: 2)
        )
        let clips = try WordCaptionClipBuilder.clips(for: pieces, style: style, positionX: 0.05)
        #expect(clips.count == pieces.count)
        for (clip, piece) in zip(clips, pieces) {
            #expect(clip.sourceKind == .text)
            #expect(clip.text?.content == piece.text)
            #expect(clip.text?.fontSize == 0.08)
            #expect(clip.text?.strokeWidth == 0.02)
            #expect(clip.text?.backgroundColor != nil)
            #expect(clip.destRange == piece.destRange)
            #expect(clip.sourceRange.start == .zero)
            #expect(clip.sourceRange.duration == piece.destRange.duration)
            #expect(clip.transform.positionY == 0.34)
            #expect(clip.transform.positionX == 0.05)
            guard let animation = clip.animation else {
                Issue.record("expected word caption animation on \(piece.text)")
                continue
            }
            #expect(animation.isValid(for: piece.destRange.duration))
            #expect(animation.tracks.map(\.property).contains(.positionY))
        }

        let track = try WordCaptionClipBuilder.track(for: pieces, style: style, positionX: 0.05)
        #expect(track.kind == .video)
        #expect(track.name == WordCaptionClipBuilder.defaultTrackName)
        #expect(track.clips.count == pieces.count)
        for (trackClip, builtClip) in zip(track.clips, clips) {
            #expect(trackClip.destRange == builtClip.destRange)
            #expect(trackClip.text?.content == builtClip.text?.content)
            #expect(trackClip.animation?.tracks.map(\.property) == [.positionY, .scale, .opacity])
        }
    }

    @Test("clip builder handles empty input without throwing")
    func clipBuilderEmpty() throws {
        #expect(try WordCaptionClipBuilder.clips(for: []).isEmpty)
        #expect(try WordCaptionClipBuilder.clip(for: WordCaptionPiece(
            text: "单条",
            destRange: try TimeRange(start: time(0), end: time(0.5)),
            wordIndex: 0,
            template: .fade
        )).text?.content == "单条")
        let track = try WordCaptionClipBuilder.track(for: [])
        #expect(track.clips.isEmpty)
        #expect(track.kind == .video)
    }

}
