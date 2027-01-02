import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

// swiftlint:disable file_length

// MARK: - Helpers and fixtures

private func time(_ seconds: Double) -> RationalTime {
    EditTime.time(seconds: seconds, denominator: 1_000) ?? .zero
}

private func makeRange(_ start: Double, _ end: Double) throws -> TimeRange {
    try TimeRange(start: time(start), end: time(end))
}

private func word(_ text: String, _ start: Double, _ end: Double) -> SemanticWord {
    SemanticWord(start: start, end: end, text: text)
}

private func makeAsset(_ name: String) throws -> MediaAsset {
    MediaAsset(
        url: URL(fileURLWithPath: "/media/\(name)"),
        duration: try RationalTime(num: 30, den: 1),
        displayName: name
    )
}

private func makeAnalysis(
    asset: MediaAsset,
    segments: [[SemanticWord]]
) -> SemanticAnalysis {
    let built = segments.map { words in
        SemanticTranscriptSegment(
            start: words.first?.start ?? 0,
            end: words.last?.end ?? 0,
            text: words.map(\.text).joined(),
            words: words
        )
    }
    return SemanticAnalysis(
        assetID: asset.id.description,
        path: asset.url.path,
        duration: 30,
        transcript: built,
        scenes: [],
        embeddedScenes: 0,
        whisperModel: "small",
        embedModel: nil
    )
}

private func makeProject(_ tracks: [Track], extraTracks: [Track] = []) throws -> Project {
    let sequence = try Sequence(name: "Main", tracks: tracks + extraTracks)
    return try Project(
        frameRate: try RationalTime(num: 30, den: 1),
        sequences: [sequence]
    )
}

private func capturedTranscript<T>(
    _ body: () throws -> T
) -> TimelineTranscriptError? {
    do {
        _ = try body()
        return nil
    } catch let error as TimelineTranscriptError {
        return error
    } catch {
        Issue.record("expected TimelineTranscriptError, got \(String(describing: error))")
        return nil
    }
}

// swiftlint:disable:next function_parameter_count
private func timelineWord(
    _ text: String,
    _ start: Double,
    _ end: Double,
    id: String,
    trackID: TrackID,
    clipID: ClipID,
    assetID: String = "asset"
) -> TimelineWord {
    TimelineWord(
        id: id,
        assetID: assetID,
        trackID: trackID,
        clipID: clipID,
        segmentIndex: 0,
        wordIndex: 0,
        text: text,
        sourceStart: time(start),
        sourceEnd: time(end),
        destinationStart: time(start),
        destinationEnd: time(end),
        isClipped: false
    )
}

private struct TrimmedFixture {
    let assetA: MediaAsset
    let assetB: MediaAsset
    let clipA: Clip
    let clipB: Clip
    let track: Track
    let sequence: Sequence
    let project: Project
    let analyses: [SemanticAnalysis]
    let transcript: TimelineTranscript
}

/// Two talking clips with a gap: clip A is trimmed on both sides (words before
/// and after the kept range must disappear, boundary words get clipped) and
/// clip B sits on a second destination window.
private func trimmedFixture() throws -> TrimmedFixture {
    let assetA = try makeAsset("talk-a.mov")
    let assetB = try makeAsset("talk-b.mov")
    let analysisA = makeAnalysis(asset: assetA, segments: [[
        word("前", 0.0, 0.15),
        word("你好", 0.15, 0.45),
        word("世界", 0.5, 0.9),
        word("再见", 1.0, 1.5),
        word("尾", 1.5, 1.7)
    ]])
    let analysisB = makeAnalysis(asset: assetB, segments: [[
        word("Second", 0.2, 0.5),
        word("line", 0.5, 0.8),
        word("here", 0.8, 1.1)
    ]])
    let clipA = try Clip(
        assetID: assetA.id,
        sourceKind: .video,
        sourceRange: try makeRange(0.2, 1.2),
        destRange: try makeRange(0.0, 1.0)
    )
    let clipB = try Clip(
        assetID: assetB.id,
        sourceKind: .video,
        sourceRange: try makeRange(0.2, 1.2),
        destRange: try makeRange(2.0, 3.0)
    )
    let track = try Track(kind: .video, name: "Talk", clips: [clipA, clipB])
    let sequence = try Sequence(name: "Main", tracks: [track])
    let project = try Project(
        frameRate: try RationalTime(num: 30, den: 1),
        sequences: [sequence]
    )
    let transcript = try TimelineTranscriptService.timelineTranscript(
        project: project,
        analyses: [analysisA, analysisB]
    )
    return TrimmedFixture(
        assetA: assetA,
        assetB: assetB,
        clipA: clipA,
        clipB: clipB,
        track: track,
        sequence: sequence,
        project: project,
        analyses: [analysisA, analysisB],
        transcript: transcript
    )
}

private struct SpeedFixture {
    let asset: MediaAsset
    let clip: Clip
    let project: Project
    let analyses: [SemanticAnalysis]
    let transcript: TimelineTranscript
}

/// A 2x clip: 2 s of source play over [1.0, 2.0) on the timeline.
private func speedFixture() throws -> SpeedFixture {
    let asset = try makeAsset("walk.mov")
    let analysis = makeAnalysis(asset: asset, segments: [[
        word("一", 0.0, 0.25),
        word("二", 0.25, 0.5),
        word("三", 0.5, 0.75),
        word("四", 0.75, 1.0),
        word("五", 1.0, 1.25),
        word("六", 1.25, 1.5),
        word("七", 1.8, 2.1)
    ]])
    let clip = try Clip(
        assetID: asset.id,
        sourceKind: .video,
        sourceRange: try makeRange(0.0, 2.0),
        destRange: try makeRange(1.0, 2.0),
        speed: try ClipSpeed(num: 2, den: 1)
    )
    let track = try Track(kind: .video, name: "Talk", clips: [clip])
    let sequence = try Sequence(name: "Main", tracks: [track])
    let project = try Project(
        frameRate: try RationalTime(num: 30, den: 1),
        sequences: [sequence]
    )
    let transcript = try TimelineTranscriptService.timelineTranscript(
        project: project,
        analyses: [analysis]
    )
    return SpeedFixture(
        asset: asset,
        clip: clip,
        project: project,
        analyses: [analysis],
        transcript: transcript
    )
}

private struct MultiTrackFixture {
    let track1: Track
    let track2: Track
    let clipC: Clip
    let project: Project
    let transcript: TimelineTranscript
}

/// Two overlapping video tracks plus a gap on track 1: word order must follow
/// destination time, and words inside the gap must not appear.
private func multiTrackFixture() throws -> MultiTrackFixture {
    let assetA = try makeAsset("a.mov")
    let assetB = try makeAsset("b.mov")
    let assetC = try makeAsset("c.mov")
    let analysisA = makeAnalysis(asset: assetA, segments: [[
        word("甲", 0.0, 0.4), word("乙", 0.6, 1.0)
    ]])
    let analysisB = makeAnalysis(asset: assetB, segments: [[
        word("子", 0.0, 0.4), word("丑", 0.6, 1.0)
    ]])
    let analysisC = makeAnalysis(asset: assetC, segments: [[
        word("丙", 0.2, 0.5)
    ]])
    let clipA = try Clip(
        assetID: assetA.id,
        sourceKind: .video,
        sourceRange: try makeRange(0.0, 1.0),
        destRange: try makeRange(0.0, 1.0)
    )
    let clipB = try Clip(
        assetID: assetB.id,
        sourceKind: .video,
        sourceRange: try makeRange(0.0, 1.0),
        destRange: try makeRange(0.2, 1.2)
    )
    let clipC = try Clip(
        assetID: assetC.id,
        sourceKind: .video,
        sourceRange: try makeRange(0.0, 1.0),
        destRange: try makeRange(2.0, 3.0)
    )
    let track1 = try Track(kind: .video, name: "V1", clips: [clipA, clipC])
    let track2 = try Track(kind: .video, name: "V2", clips: [clipB])
    let sequence = try Sequence(name: "Main", tracks: [track1, track2])
    let project = try Project(
        frameRate: try RationalTime(num: 30, den: 1),
        sequences: [sequence]
    )
    let transcript = try TimelineTranscriptService.timelineTranscript(
        project: project,
        analyses: [analysisA, analysisB, analysisC]
    )
    return MultiTrackFixture(
        track1: track1,
        track2: track2,
        clipC: clipC,
        project: project,
        transcript: transcript
    )
}

// MARK: - Timeline transcript

@Suite("Timeline transcript")
struct TimelineTranscriptTests {
    @Test("trimmed clips keep only kept-range words with clipped boundary times")
    func trimmedClipMapping() throws {
        let fixture = try trimmedFixture()
        let transcript = fixture.transcript
        #expect(transcript.sequenceID == fixture.sequence.id)
        #expect(transcript.missingAssetIDs.isEmpty)
        #expect(transcript.words.map(\.text) == ["你好", "世界", "再见", "Second", "line", "here"])
        #expect(
            transcript.words.map(\.destinationStart)
                == [time(0), time(0.3), time(0.8), time(2.0), time(2.3), time(2.6)]
        )
        #expect(
            transcript.words.map(\.destinationEnd)
                == [time(0.25), time(0.7), time(1.0), time(2.3), time(2.6), time(2.9)]
        )
        #expect(transcript.words.map(\.isClipped) == [true, false, true, false, false, false])
        #expect(
            transcript.words.map(\.sourceStart)
                == [time(0.2), time(0.5), time(1.0), time(0.2), time(0.5), time(0.8)]
        )
        #expect(
            transcript.words.map(\.sourceEnd)
                == [time(0.45), time(0.9), time(1.2), time(0.5), time(0.8), time(1.1)]
        )
        #expect(transcript.words.map(\.clipID) == [
            fixture.clipA.id, fixture.clipA.id, fixture.clipA.id,
            fixture.clipB.id, fixture.clipB.id, fixture.clipB.id
        ])
        #expect(transcript.words.map(\.wordIndex) == [1, 2, 3, 0, 1, 2])
        #expect(transcript.words.first?.id == "\(fixture.clipA.id.description)#0#1")
    }

    @Test("segments carry clip ids, ranges and edited text")
    func segmentMapping() throws {
        let fixture = try trimmedFixture()
        let transcript = fixture.transcript
        #expect(transcript.segments.count == 2)
        let first = try #require(transcript.segments.first)
        #expect(first.clipID == fixture.clipA.id)
        #expect(first.trackID == fixture.track.id)
        #expect(first.assetID == fixture.assetA.id.description)
        #expect(first.text == "你好世界再见")
        #expect(first.isClipped)
        #expect(first.destinationRange == (try makeRange(0.0, 1.0)))
        #expect(first.sourceRange == (try makeRange(0.2, 1.2)))
        #expect(first.words.map(\.text) == ["你好", "世界", "再见"])
        let second = try #require(transcript.segments.dropFirst().first)
        #expect(second.clipID == fixture.clipB.id)
        #expect(second.text == "Second line here")
        #expect(!second.isClipped)
        #expect(second.destinationRange == (try makeRange(2.0, 2.9)))
        #expect(second.sourceRange == (try makeRange(0.2, 1.1)))
        #expect(transcript.plainText == "你好世界再见Second line here")
    }

    @Test("words can be queried by asset and destination range")
    func wordQueries() throws {
        let fixture = try trimmedFixture()
        let transcript = fixture.transcript
        #expect(transcript.words(forAsset: fixture.assetB.id.description).map(\.text) == ["Second", "line", "here"])
        #expect(transcript.words(forAsset: "unknown").isEmpty)
        let window = try makeRange(0.25, 0.8)
        #expect(transcript.words(in: window).map(\.text) == ["世界"])
        // Overlap semantics: a word counts when it genuinely intersects the
        // half-open window; touching a boundary alone does not.
        #expect(transcript.words(in: try makeRange(1.0, 2.0)).isEmpty)
        #expect(transcript.words(in: try makeRange(2.2, 2.7)).map(\.text) == ["Second", "line", "here"])
    }

    @Test("2x speed compresses destination times and clips trailing words")
    func speedMapping() throws {
        let fixture = try speedFixture()
        let transcript = fixture.transcript
        #expect(transcript.words.map(\.text) == ["一", "二", "三", "四", "五", "六", "七"])
        #expect(
            transcript.words.map(\.destinationStart)
                == [time(1.0), time(1.125), time(1.25), time(1.375), time(1.5), time(1.625), time(1.9)]
        )
        #expect(
            transcript.words.map(\.destinationEnd)
                == [time(1.125), time(1.25), time(1.375), time(1.5), time(1.625), time(1.75), time(2.0)]
        )
        #expect(transcript.words.map(\.isClipped) == [false, false, false, false, false, false, true])
        let last = try #require(transcript.words.last)
        #expect(last.sourceEnd == time(2.0))
        #expect(last.destinationEnd == fixture.clip.destRange.end)
        let segment = try #require(transcript.segments.first)
        #expect(segment.isClipped)
        #expect(segment.destinationRange == (try makeRange(1.0, 2.0)))
    }

    @Test("multiple tracks and gaps order words by destination time")
    func multipleTracksAndGaps() throws {
        let fixture = try multiTrackFixture()
        let transcript = fixture.transcript
        #expect(transcript.words.map(\.text) == ["甲", "子", "乙", "丑", "丙"])
        #expect(
            transcript.words.map(\.destinationStart)
                == [time(0.0), time(0.2), time(0.6), time(0.8), time(2.2)]
        )
        #expect(
            transcript.words.map(\.destinationEnd)
                == [time(0.4), time(0.6), time(1.0), time(1.2), time(2.5)]
        )
        #expect(transcript.words[0].trackID == fixture.track1.id)
        #expect(transcript.words[1].trackID == fixture.track2.id)
        #expect(transcript.words[4].trackID == fixture.track1.id)
        #expect(transcript.words[4].clipID == fixture.clipC.id)
        #expect(transcript.segments.map(\.text) == ["甲乙", "子丑", "丙"])
        #expect(transcript.words(in: try makeRange(1.0, 2.0)).map(\.text) == ["丑"])
        #expect(transcript.words(in: try makeRange(1.2, 2.0)).isEmpty)
        #expect(transcript.missingAssetIDs.isEmpty)
    }

    @Test("missing analyses are reported and non-speech clips are ignored")
    func missingAssetsAndCaptionClips() throws {
        let assetA = try makeAsset("a.mov")
        let assetB = try makeAsset("b.mov")
        let analysisA = makeAnalysis(asset: assetA, segments: [[
            word("甲", 0.0, 0.4), word("乙", 0.6, 1.0)
        ]])
        let clipA = try Clip(
            assetID: assetA.id,
            sourceKind: .video,
            sourceRange: try makeRange(0.0, 1.0),
            destRange: try makeRange(0.0, 1.0)
        )
        let clipB = try Clip(
            assetID: assetB.id,
            sourceKind: .video,
            sourceRange: try makeRange(0.0, 1.0),
            destRange: try makeRange(0.0, 1.0)
        )
        let trackA = try Track(kind: .video, name: "V1", clips: [clipA])
        let trackB = try Track(kind: .video, name: "V2", clips: [clipB])
        let captionTrack = try Track(
            kind: .video,
            name: "Captions",
            clips: [try captionClip()]
        )
        let sequence = try Sequence(name: "Main", tracks: [trackA, trackB, captionTrack])
        let project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        #expect(TimelineTranscriptService.referencedAssetIDs(in: sequence) == [assetA.id, assetB.id])
        let transcript = try TimelineTranscriptService.timelineTranscript(
            project: project,
            analyses: [analysisA]
        )
        #expect(transcript.words.map(\.text) == ["甲", "乙"])
        #expect(transcript.missingAssetIDs == [assetB.id.description])
        #expect(transcript.segments.count == 1)
    }

    @Test("sequence resolution and option validation report typed errors")
    func resolutionAndValidation() throws {
        let fixture = try trimmedFixture()
        let sequence = fixture.sequence
        #expect(try TimelineTranscriptService.resolveSequence(in: fixture.project) == sequence)
        #expect(
            try TimelineTranscriptService.resolveSequence(in: fixture.project, sequenceID: sequence.id)
                == sequence
        )
        let unknown = SequenceID()
        #expect(
            capturedTranscript {
                try TimelineTranscriptService.resolveSequence(in: fixture.project, sequenceID: unknown)
            } == .sequenceNotFound(unknown.description)
        )
        let empty = try Project(frameRate: try RationalTime(num: 30, den: 1), sequences: [])
        #expect(
            capturedTranscript {
                try TimelineTranscriptService.resolveSequence(in: empty)
            } == .sequenceNotFound("project has no root sequence")
        )
        let options = TimelineTranscriptOptions(denominator: 0)
        #expect(
            capturedTranscript {
                try TimelineTranscriptService.timelineTranscript(
                    project: fixture.project,
                    analyses: fixture.analyses,
                    options: options
                )
            } == .invalidOptions("denominator must be positive")
        )
    }

    @Test("rounding modes and grid helpers control word time precision")
    func roundingModes() throws {
        let asset = try makeAsset("r.mov")
        let words = [word("x", 0.0006, 0.0016)]
        let clip = try Clip(
            assetID: asset.id,
            sourceKind: .video,
            sourceRange: try makeRange(0.0, 1.0),
            destRange: try makeRange(0.0, 1.0)
        )
        let project = try makeProject([try Track(kind: .video, name: "V", clips: [clip])])
        func mapped(_ rounding: TranscriptRounding) throws -> TimelineWord {
            let transcript = try TimelineTranscriptService.timelineTranscript(
                project: project,
                analyses: [makeAnalysis(asset: asset, segments: [words])],
                options: TimelineTranscriptOptions(denominator: 1_000, rounding: rounding)
            )
            return try #require(transcript.words.first)
        }
        let nearest = try mapped(.nearest)
        #expect(nearest.destinationStart == time(0.001))
        #expect(nearest.destinationEnd == time(0.002))
        let floor = try mapped(.floor)
        #expect(floor.destinationStart == time(0.0))
        #expect(floor.destinationEnd == time(0.001))
        let ceil = try mapped(.ceil)
        #expect(ceil.destinationStart == time(0.001))
        #expect(ceil.destinationEnd == time(0.002))
        #expect(TranscriptTimeGrid.round(seconds: 0.1234, denominator: 1_000, rounding: .ceil) == time(0.124))
        #expect(TranscriptTimeGrid.round(seconds: 0.1234, denominator: 1_000, rounding: .floor) == time(0.123))
        #expect(TranscriptTimeGrid.round(seconds: .nan, denominator: 1_000, rounding: .nearest) == nil)
        #expect(TranscriptTimeGrid.round(seconds: 1, denominator: 0, rounding: .nearest) == nil)
        #expect(TranscriptTimeGrid.round(time(1), denominator: 0, rounding: .nearest) == time(1))
    }
}

private func captionClip() throws -> Clip {
    let standalone = TimelineTranscript(
        sequenceID: SequenceID(),
        words: [
            timelineWord(
                "字", 0.0, 0.4,
                id: "w",
                trackID: TrackID(),
                clipID: ClipID()
            )
        ],
        segments: []
    )
    let caption = try #require(TranscriptCaptionPlanner.captions(for: standalone).first)
    return try #require(try TranscriptCaptionPlanner.clips(for: [caption]).first)
}

// MARK: - Word removal

@Suite("Word removal")
struct WordRemovalTests {
    @Test("adjacent and overlapping words merge into sorted non-overlapping ranges")
    func mergesAdjacentAndOverlapping() throws {
        let trackID = TrackID()
        let clipID = ClipID()
        let wordOne = timelineWord("一", 0.5, 1.0, id: "w1", trackID: trackID, clipID: clipID)
        let wordTwo = timelineWord("二", 1.0, 1.2, id: "w2", trackID: trackID, clipID: clipID)
        let wordFive = timelineWord("五", 1.05, 1.10, id: "w5", trackID: trackID, clipID: clipID)
        let wordThree = timelineWord("三", 2.0, 2.4, id: "w3", trackID: trackID, clipID: clipID)
        let wordFour = timelineWord("四", 2.3, 2.5, id: "w4", trackID: trackID, clipID: clipID)
        let selected = [wordThree, wordOne, wordFive, wordTwo, wordFour]
        let ranges = WordRemovalPlanner.wordRemovalRanges(selectedWords: selected)
        #expect(ranges == [try makeRange(0.48, 1.22), try makeRange(1.98, 2.52)])
        let merged = WordRemovalPlanner.mergedRanges(selectedWords: selected)
        #expect(merged.map(\.wordIDs) == [["w1", "w2", "w5"], ["w3", "w4"]])
        #expect(merged.map(\.range) == ranges)
        // Sorted, non-overlapping and never empty.
        for (index, range) in ranges.enumerated() {
            #expect(range.start < range.end)
            if index > 0 {
                #expect(ranges[index - 1].end <= range.start)
            }
        }
    }

    @Test("padding clamps to bounds and collapsed selection never emits a range")
    func paddingAndCollapsedWords() throws {
        let trackID = TrackID()
        let clipID = ClipID()
        let head = timelineWord("头", 0.0, 0.3, id: "head", trackID: trackID, clipID: clipID)
        let tail = timelineWord("尾", 2.4, 2.5, id: "tail", trackID: trackID, clipID: clipID)
        let beyond = timelineWord("外", 2.6, 2.7, id: "beyond", trackID: trackID, clipID: clipID)
        let options = WordRemovalOptions(padding: time(0.05), lowerBound: time(0.1), upperBound: time(2.5))
        let ranges = WordRemovalPlanner.wordRemovalRanges(
            selectedWords: [tail, beyond, head],
            options: options
        )
        #expect(ranges == [try makeRange(0.1, 0.35), try makeRange(2.35, 2.5)])
        let droppedByFloor = WordRemovalPlanner.wordRemovalRanges(
            selectedWords: [timelineWord("低", 0.0, 0.2, id: "low", trackID: trackID, clipID: clipID)],
            options: WordRemovalOptions(padding: time(0.05), lowerBound: time(0.5))
        )
        #expect(droppedByFloor.isEmpty)
        let negative = WordRemovalPlanner.wordRemovalRanges(
            selectedWords: [timelineWord("负", 1.0, 1.5, id: "neg", trackID: trackID, clipID: clipID)],
            options: WordRemovalOptions(padding: time(-0.5))
        )
        #expect(negative == [try makeRange(1.0, 1.5)])
        let collapsed = timelineWord("坍", 1.0, 1.0, id: "collapsed", trackID: trackID, clipID: clipID)
        let normal = timelineWord("常", 2.0, 2.2, id: "normal", trackID: trackID, clipID: clipID)
        #expect(WordRemovalPlanner.wordRemovalRanges(selectedWords: [collapsed]) == [try makeRange(0.98, 1.02)])
        #expect(
            WordRemovalPlanner.wordRemovalRanges(selectedWords: [collapsed, normal])
                == [try makeRange(0.98, 1.02), try makeRange(1.98, 2.22)]
        )
        #expect(WordRemovalPlanner.wordRemovalRanges(selectedWords: []).isEmpty)
        #expect(WordRemovalPlanner.mergedRanges(selectedWords: [collapsed]).first?.wordIDs == ["collapsed"])
    }

    @Test("plans group words by track and emit calls in descending range order")
    func plansGroupByTrack() throws {
        let track1 = TrackID()
        let track2 = TrackID()
        let clip1 = ClipID()
        let clip2 = ClipID()
        let t1w1 = timelineWord("甲", 1.0, 1.5, id: "t1w1", trackID: track1, clipID: clip1)
        let t1w2 = timelineWord("乙", 2.0, 2.2, id: "t1w2", trackID: track1, clipID: clip1)
        let t2w1 = timelineWord("丙", 0.5, 0.9, id: "t2w1", trackID: track2, clipID: clip2)
        let sequenceID = SequenceID()
        let plans = WordRemovalPlanner.rippleDeletePlans(
            selectedWords: [t1w1, t2w1, t1w2],
            sequenceID: sequenceID
        )
        #expect(plans.map(\.trackID) == [track1, track2])
        #expect(plans[0].ranges == [try makeRange(0.98, 1.52), try makeRange(1.98, 2.22)])
        #expect(plans[0].orderedCalls.map(\.range) == [try makeRange(1.98, 2.22), try makeRange(0.98, 1.52)])
        #expect(plans[0].orderedCalls.allSatisfy { $0.sequenceID == sequenceID && $0.trackID == track1 })
        #expect(plans[1].ranges == [try makeRange(0.48, 0.92)])
        #expect(plans[1].orderedCalls.count == 1)
        #expect(WordRemovalPlanner.rippleDeletePlans(selectedWords: [], sequenceID: sequenceID).isEmpty)
    }

    @Test("ripple delete call JSON round-trips through ToolInvocation decoding")
    func callJSONRoundTrip() throws {
        let sequenceID = SequenceID()
        let trackID = TrackID()
        let target = try makeRange(4.98, 5.52)
        let json = try WordRemovalPlanner.rippleDeleteCallJSON(
            sequenceID: sequenceID,
            trackID: trackID,
            range: target,
            expectedTimelineVersion: 3
        )
        let call = try JSONDecoder().decode(ToolCall.self, from: JSONEncoder().encode(json))
        #expect(call.expectedTimelineVersion == 3)
        guard case .rippleDelete(let args) = call.invocation else {
            Issue.record("expected ripple_delete invocation")
            return
        }
        #expect(args.sequenceID == sequenceID)
        #expect(args.trackID == trackID)
        #expect(args.range == target)
        let invocation = try WordRemovalPlanner.rippleDeleteInvocation(
            sequenceID: sequenceID,
            trackID: trackID,
            range: target
        )
        guard case .rippleDelete = invocation else {
            Issue.record("expected ripple_delete invocation")
            return
        }
    }

    @Test("ripple delete plan applies through ToolEngine closing every gap")
    // swiftlint:disable:next function_body_length
    func engineAppliesRipplePlan() throws {
        let assetA = try makeAsset("a.mov")
        let assetB = try makeAsset("b.mov")
        let clipA = try Clip(
            assetID: assetA.id,
            sourceKind: .video,
            sourceRange: try makeRange(0.0, 4.0),
            destRange: try makeRange(0.0, 4.0)
        )
        let clipB = try Clip(
            assetID: assetB.id,
            sourceKind: .video,
            sourceRange: try makeRange(0.0, 4.0),
            destRange: try makeRange(4.0, 8.0)
        )
        let track = try Track(kind: .video, name: "V1", clips: [clipA, clipB])
        let sequence = try Sequence(name: "Main", tracks: [track])
        let project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        let wordA = timelineWord("甲", 0.5, 1.0, id: "wA", trackID: track.id, clipID: clipA.id)
        let wordB = timelineWord("乙", 5.0, 5.5, id: "wB", trackID: track.id, clipID: clipB.id)
        let planJSON = try WordRemovalPlanner.rippleDeletePlanJSON(
            selectedWords: [wordB, wordA],
            sequenceID: sequence.id,
            expectedTimelineVersion: 0
        )
        let plan = try JSONDecoder().decode(ToolPlan.self, from: JSONEncoder().encode(planJSON))
        #expect(plan.invocations.count == 2)
        guard case .rippleDelete(let first) = plan.invocations[0],
              case .rippleDelete(let second) = plan.invocations[1] else {
            Issue.record("expected two ripple_delete calls")
            return
        }
        #expect(first.range == (try makeRange(4.98, 5.52)))
        #expect(second.range == (try makeRange(0.48, 1.02)))
        var engine = ToolEngine(project: project, timelineVersion: 0)
        let result = engine.apply(plan)
        #expect(result.isOK)
        #expect(result.timelineVersion == 1)
        #expect(engine.timelineVersion == 1)
        let finalTrack = try #require(engine.project.sequences.first?.tracks.first)
        let clips = finalTrack.clips
        #expect(clips.count >= 2)
        // 8.0s minus two 0.54s deletions.
        #expect(clips.last?.destRange.end == time(6.92))
        let total = try clips.reduce(RationalTime.zero) { try $0 + $1.destRange.duration }
        #expect(total == time(6.92))
        for (index, clip) in clips.enumerated() where index > 0 {
            #expect(clips[index - 1].destRange.end <= clip.destRange.start)
        }
        #expect(clips.allSatisfy { $0.destRange.start < $0.destRange.end })
    }

    @Test("single-plan tool plan carries one ripple delete call")
    func singleToolPlan() throws {
        let sequenceID = SequenceID()
        let trackID = TrackID()
        let plan = try WordRemovalPlanner.rippleDeleteToolPlan(
            sequenceID: sequenceID,
            trackID: trackID,
            ranges: [try makeRange(1.0, 1.5)],
            expectedTimelineVersion: 2
        )
        #expect(plan.expectedTimelineVersion == 2)
        #expect(plan.invocations.count == 1)
        guard case .rippleDelete(let args) = plan.invocations[0] else {
            Issue.record("expected ripple_delete invocation")
            return
        }
        #expect(args.range == (try makeRange(1.0, 1.5)))
        #expect(args.sequenceID == sequenceID)
        #expect(args.trackID == trackID)
    }
}

// MARK: - Transcript captions

@Suite("Transcript captions")
// swiftlint:disable:next type_body_length
struct TranscriptCaptionTests {
    @Test("default style is data-driven bottom-center with readable size")
    func defaultStyle() {
        let style = TranscriptCaptionStyle.default
        #expect(style.anchor == .bottomCenter)
        #expect(style.subtitle.fontSize == 0.06)
        #expect(style.subtitle.color == .white)
        #expect(style.subtitle.alignment == .center)
        #expect(style.subtitle.strokeWidth == 0.01)
        #expect(style.subtitle.strokeColor == .black)
        #expect(style.subtitle.backgroundColor == .black)
        #expect(style.subtitle.backgroundOpacity == 0.45)
        #expect(style.positionY == 0.36)
        #expect(style.resolvedSubtitle.positionY == 0.36)
        let top = TranscriptCaptionStyle(anchor: .topCenter, subtitle: style.subtitle)
        #expect(top.positionY == -0.36)
        #expect(top.resolvedSubtitle.positionY == -0.36)
        let center = TranscriptCaptionStyle(anchor: .center, subtitle: style.subtitle)
        #expect(center.positionY == 0)
    }

    @Test("trimmed timeline splits captions at gaps and character limits")
    func trimmedCaptions() throws {
        let fixture = try trimmedFixture()
        let captions = TranscriptCaptionPlanner.captions(for: fixture.transcript)
        #expect(captions.map(\.text) == ["你好世界再见", "Second line here"])
        #expect(captions.map(\.destinationRange) == [try makeRange(0.0, 1.0), try makeRange(2.0, 2.9)])
        #expect(captions.map(\.id) == ["caption#0", "caption#1"])
        #expect(captions[0].words.map(\.text) == ["你好", "世界", "再见"])
        #expect(captions[1].words.map(\.text) == ["Second", "line", "here"])
        #expect(captions.allSatisfy { $0.positionY == 0.36 })
        #expect(captions.allSatisfy { $0.style == TranscriptCaptionStyle.default.subtitle })
        let narrow = TranscriptCaptionPlanner.captions(
            for: fixture.transcript,
            options: TranscriptCaptionOptions(maxCharacters: 8)
        )
        #expect(narrow.map(\.text) == ["你好世界再见", "Second", "line", "here"])
        #expect(
            narrow.map(\.destinationRange)
                == [
                    try makeRange(0.0, 1.0),
                    try makeRange(2.0, 2.3), try makeRange(2.3, 2.6), try makeRange(2.6, 2.9)
                ]
        )
    }

    private func singleClipTranscript(_ source: [SemanticWord]) -> TimelineTranscript {
        let trackID = TrackID()
        let clipID = ClipID()
        let built = source.enumerated().map { index, item in
            timelineWord(item.text, item.start, item.end, id: "w\(index)", trackID: trackID, clipID: clipID)
        }
        return TimelineTranscript(sequenceID: SequenceID(), words: built, segments: [])
    }

    @Test("captions break after punctuation, long pauses and duration limits")
    func captionBreakRules() {
        let punctuated = singleClipTranscript([
            word("你好", 0, 0.3), word("。", 0.3, 0.4), word("今天", 0.6, 0.9), word("好", 0.9, 1.1)
        ])
        let kept = TranscriptCaptionPlanner.captions(for: punctuated)
        #expect(kept.map(\.text) == ["你好。", "今天好"])
        #expect(kept.map(\.destinationRange) == [try? makeRange(0.0, 0.4), try? makeRange(0.6, 1.1)])
        let joined = TranscriptCaptionPlanner.captions(
            for: punctuated,
            options: TranscriptCaptionOptions(breakAfterPunctuation: false)
        )
        #expect(joined.map(\.text) == ["你好。今天好"])
        #expect(joined.map(\.destinationRange) == [try? makeRange(0.0, 1.1)])

        let paused = singleClipTranscript([word("甲", 0, 0.3), word("乙", 0.5, 0.8)])
        #expect(
            TranscriptCaptionPlanner.captions(
                for: paused,
                options: TranscriptCaptionOptions(maxWordGapSeconds: 0.1)
            ).map(\.text) == ["甲", "乙"]
        )
        #expect(
            TranscriptCaptionPlanner.captions(
                for: paused,
                options: TranscriptCaptionOptions(maxWordGapSeconds: 0.3)
            ).map(\.text) == ["甲乙"]
        )

        let long = singleClipTranscript([word("一", 0, 0.8), word("二", 0.8, 1.6), word("三", 1.6, 2.4)])
        #expect(
            TranscriptCaptionPlanner.captions(
                for: long,
                options: TranscriptCaptionOptions(maxDurationSeconds: 1.5)
            ).map(\.text) == ["一", "二", "三"]
        )
        let twoLines = TranscriptCaptionPlanner.captions(
            for: long,
            options: TranscriptCaptionOptions(maxDurationSeconds: 2.0)
        )
        #expect(twoLines.map(\.text) == ["一二", "三"])
        #expect(twoLines.map(\.destinationRange) == [try? makeRange(0.0, 1.6), try? makeRange(1.6, 2.4)])
    }

    @Test("a single overlong word is chunked with SubtitleBuilder line breaking")
    func overlongWordChunking() throws {
        #expect(SubtitleBuilder.chunks("一二三四五六七八九十", maxCharacters: 4) == ["一二三四", "五六七八", "九十"])
        let transcript = singleClipTranscript([word("一二三四五六七八九十", 0.0, 2.0)])
        let captions = TranscriptCaptionPlanner.captions(
            for: transcript,
            options: TranscriptCaptionOptions(maxCharacters: 4)
        )
        #expect(captions.map(\.text) == ["一二三四", "五六七八", "九十"])
        #expect(
            captions.map(\.destinationRange)
                == [try makeRange(0.0, 0.8), try makeRange(0.8, 1.6), try makeRange(1.6, 2.0)]
        )
        #expect(captions.map(\.id) == ["caption#0", "caption#1", "caption#2"])
        #expect(captions.allSatisfy { $0.words.count == 1 })
    }

    @Test("caption timing after trim and 2x speed splits by duration")
    func captionTimingUnderSpeed() throws {
        let fixture = try speedFixture()
        let captions = TranscriptCaptionPlanner.captions(
            for: fixture.transcript,
            options: TranscriptCaptionOptions(maxDurationSeconds: 0.5)
        )
        // A caption whose words span exactly 0.5s stays within the limit.
        #expect(captions.map(\.text) == ["一二三四", "五六七"])
        #expect(captions.map(\.destinationRange) == [try makeRange(1.0, 1.5), try makeRange(1.5, 2.0)])
        #expect(captions[0].words.map(\.text) == ["一", "二", "三", "四"])
        #expect(captions[1].words.map(\.text) == ["五", "六", "七"])
        #expect(fixture.transcript.words.count == 7)
    }

    @Test("empty transcripts and empty selections produce no captions or clips")
    func emptyInputs() throws {
        let empty = TimelineTranscript(sequenceID: SequenceID(), words: [], segments: [])
        #expect(TranscriptCaptionPlanner.captions(for: empty).isEmpty)
        #expect(try TranscriptCaptionPlanner.clips(for: []).isEmpty)
        #expect(try TranscriptCaptionPlanner.textTrack(for: []).clips.isEmpty)
        let sequenceID = SequenceID()
        let trackID = TrackID()
        let planJSON = try TranscriptCaptionPlanner.insertTextClipPlanJSON(
            captions: [],
            sequenceID: sequenceID,
            trackID: trackID,
            expectedTimelineVersion: 0
        )
        let plan = try JSONDecoder().decode(ToolPlan.self, from: JSONEncoder().encode(planJSON))
        #expect(plan.invocations.isEmpty)
    }

    @Test("splitCaption reuses the same limits and keeps the caption window")
    func splitCaption() throws {
        let transcript = singleClipTranscript([word("一二三四五六七八九十", 0.0, 2.0)])
        let caption = try #require(
            TranscriptCaptionPlanner.captions(
                for: transcript,
                options: TranscriptCaptionOptions(maxCharacters: 20)
            ).first
        )
        #expect(caption.text == "一二三四五六七八九十")
        let pieces = TranscriptCaptionPlanner.splitCaption(
            caption,
            options: TranscriptCaptionOptions(maxCharacters: 4)
        )
        #expect(pieces.map(\.text) == ["一二三四", "五六七八", "九十"])
        #expect(pieces.map(\.id) == ["caption#0#0", "caption#0#1", "caption#0#2"])
        #expect(
            pieces.map(\.destinationRange)
                == [try makeRange(0.0, 0.8), try makeRange(0.8, 1.6), try makeRange(1.6, 2.0)]
        )
        #expect(pieces.allSatisfy { $0.positionY == 0.36 })
        #expect(pieces.allSatisfy { $0.style == TranscriptCaptionStyle.default.subtitle })
    }

    @Test("clips match caption data and build a non-overlapping text track")
    func clipDescriptorsAndTrack() throws {
        let fixture = try trimmedFixture()
        let captions = TranscriptCaptionPlanner.captions(for: fixture.transcript)
        let clips = try TranscriptCaptionPlanner.clips(for: captions)
        #expect(clips.count == 2)
        #expect(clips.map(\.sourceKind) == [.text, .text])
        #expect(clips.map { $0.text?.content } == ["你好世界再见", "Second line here"])
        #expect(clips.map(\.destRange) == [try makeRange(0.0, 1.0), try makeRange(2.0, 2.9)])
        #expect(clips.map(\.sourceRange) == [try makeRange(0.0, 1.0), try makeRange(0.0, 0.9)])
        let firstText = try #require(clips.first?.text)
        #expect(firstText.fontSize == 0.06)
        #expect(firstText.strokeWidth == 0.01)
        #expect(firstText.backgroundColor == ClipColorRGB.black)
        #expect(firstText.backgroundOpacity == 0.45)
        #expect(clips.allSatisfy { $0.transform.positionX == 0 })
        #expect(clips.allSatisfy { abs($0.transform.positionY - 0.36) < 1e-9 })
        let track = try TranscriptCaptionPlanner.textTrack(for: captions)
        #expect(track.kind == .video)
        #expect(track.name == "口播字幕")
        #expect(track.clips.count == 2)
        #expect(track.clips[0].destRange.end <= track.clips[1].destRange.start)
        #expect(try TranscriptCaptionPlanner.textTrack(for: captions, name: "字幕").name == "字幕")
    }

    @Test("insert_text_clip arguments carry full style and placement pairs transform")
    func insertArguments() throws {
        let fixture = try trimmedFixture()
        let captions = TranscriptCaptionPlanner.captions(for: fixture.transcript)
        let sequenceID = fixture.sequence.id
        let trackID = TrackID()
        let clipID = ClipID()
        let args = TranscriptCaptionPlanner.insertTextClipArguments(
            for: captions[0],
            sequenceID: sequenceID,
            trackID: trackID,
            clipID: clipID
        )
        #expect(args.sequenceID == sequenceID)
        #expect(args.trackID == trackID)
        #expect(args.clipID == clipID)
        #expect(args.destination == time(0.0))
        #expect(args.duration == time(1.0))
        #expect(args.text.content == "你好世界再见")
        #expect(args.text.fontSize == 0.06)
        #expect(args.text.alignment == .center)
        #expect(args.text.strokeWidth == 0.01)
        #expect(args.text.backgroundOpacity == 0.45)
        let transform = TranscriptCaptionPlanner.setTransformArguments(clipID: clipID, positionY: 0.36)
        #expect(transform.clipID == clipID)
        #expect(transform.transform.positionY == 0.36)
        guard case .insertTextClip(let decodedArgs) = try TranscriptCaptionPlanner
            .insertTextClipInvocation(for: captions[0], sequenceID: sequenceID, trackID: trackID, clipID: clipID) else {
            Issue.record("expected insert_text_clip invocation")
            return
        }
        #expect(decodedArgs.clipID == clipID)
        #expect(decodedArgs.text.content == "你好世界再见")
    }

    @Test("insert plan pairs insert with transform and applies through ToolEngine")
    func insertPlanEngine() throws {
        let fixture = try trimmedFixture()
        let captions = TranscriptCaptionPlanner.captions(for: fixture.transcript)
        let textTrack = try Track(kind: .video, name: "字幕", clips: [])
        let sequence = try Sequence(name: "Main", tracks: [fixture.track, textTrack])
        let project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        let planJSON = try TranscriptCaptionPlanner.insertTextClipPlanJSON(
            captions: captions,
            sequenceID: sequence.id,
            trackID: textTrack.id,
            expectedTimelineVersion: 0
        )
        let plan = try JSONDecoder().decode(ToolPlan.self, from: JSONEncoder().encode(planJSON))
        #expect(plan.invocations.count == 4)
        guard case .insertTextClip(let firstInsert) = plan.invocations[0],
              case .setClipTransform(let firstTransform) = plan.invocations[1],
              case .insertTextClip(let secondInsert) = plan.invocations[2],
              case .setClipTransform(let secondTransform) = plan.invocations[3] else {
            Issue.record("expected insert/transform call pairs")
            return
        }
        #expect(firstInsert.text.content == "你好世界再见")
        #expect(firstInsert.destination == time(0.0))
        #expect(firstInsert.duration == time(1.0))
        #expect(firstInsert.trackID == textTrack.id)
        #expect(firstInsert.sequenceID == sequence.id)
        #expect(firstTransform.clipID == firstInsert.clipID)
        #expect(firstTransform.transform.positionY == 0.36)
        #expect(secondInsert.text.content == "Second line here")
        #expect(secondInsert.destination == time(2.0))
        #expect(secondInsert.duration == time(0.9))
        #expect(secondTransform.clipID == secondInsert.clipID)
        #expect(secondTransform.clipID != firstTransform.clipID)
        #expect(secondTransform.transform.positionY == 0.36)

        var engine = ToolEngine(project: project, timelineVersion: 0)
        let result = engine.apply(plan)
        #expect(result.isOK)
        #expect(result.timelineVersion == 1)
        let applied = try #require(engine.project.sequences.first?.tracks.first { $0.id == textTrack.id })
        #expect(applied.clips.map { $0.text?.content } == ["你好世界再见", "Second line here"])
        #expect(applied.clips.map(\.destRange) == [try makeRange(0.0, 1.0), try makeRange(2.0, 2.9)])
        #expect(applied.clips.allSatisfy { $0.sourceKind == .text })
        #expect(applied.clips.allSatisfy { abs($0.transform.positionY - 0.36) < 1e-9 })
    }
}
