// swiftlint:disable file_length
import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

/// Fake sidecar client so lifecycle, validation and error mapping can be
/// tested without launching the Python process or loading models.
private final class FakeSemanticClient: MediaLibrarySemanticClient {
    struct AnalyzeCall: Equatable {
        let assetID: AssetID
        let path: URL
        let transcribe: Bool
        let embed: Bool
    }

    struct SearchCall: Equatable {
        let query: String
        let topK: Int
        let excluding: [AssetID]
    }

    var analyses: [String: SemanticAnalysis] = [:]
    var matches: [SemanticMatch] = []
    var statusValue = SemanticStatus(version: "0.1.0", indexedAssets: 2, indexedScenes: 5)
    var analyzeError: SemanticError?
    /// Error thrown only while transcription is requested (silent B-roll).
    var transcribeError: SemanticError?
    var searchError: SemanticError?
    var statusError: SemanticError?
    private(set) var analyzeCalls: [AnalyzeCall] = []
    private(set) var searchCalls: [SearchCall] = []
    private(set) var statusCalls = 0

    func analyze(
        assetID: AssetID,
        path: URL,
        transcribe: Bool,
        embed: Bool
    ) throws -> SemanticAnalysis {
        analyzeCalls.append(
            AnalyzeCall(assetID: assetID, path: path, transcribe: transcribe, embed: embed)
        )
        if let analyzeError {
            throw analyzeError
        }
        if transcribe, let transcribeError {
            throw transcribeError
        }
        guard let analysis = analyses[MediaLibraryMapping.assetKey(assetID.description)] else {
            throw SemanticError.server(
                code: "asset_not_found",
                message: "No media at \(path.path)"
            )
        }
        return analysis
    }

    func search(
        query: String,
        topK: Int,
        excluding: [AssetID]
    ) throws -> [SemanticMatch] {
        searchCalls.append(SearchCall(query: query, topK: topK, excluding: excluding))
        if let searchError {
            throw searchError
        }
        return matches
    }

    func status() throws -> SemanticStatus {
        statusCalls += 1
        if let statusError {
            throw statusError
        }
        return statusValue
    }

    func ping() throws {}
}

private func time(_ seconds: Double) -> RationalTime {
    EditTime.time(seconds: seconds, denominator: 1_000) ?? .zero
}

private func asset(
    _ name: String,
    id: AssetID = AssetID()
) throws -> MediaAsset {
    MediaAsset(
        id: id,
        url: URL(fileURLWithPath: "/media/\(name)"),
        duration: try RationalTime(num: 10, den: 1),
        displayName: name
    )
}

private func analysis(
    for asset: MediaAsset,
    words: [SemanticWord] = []
) -> SemanticAnalysis {
    let transcript: [SemanticTranscriptSegment]
    if words.isEmpty {
        transcript = []
    } else {
        transcript = [
            SemanticTranscriptSegment(
                start: 0,
                end: words.last?.end ?? 0,
                text: words.map(\.text).joined(),
                words: words
            )
        ]
    }
    return SemanticAnalysis(
        assetID: asset.id.description,
        path: asset.url.path,
        duration: 4,
        transcript: transcript,
        scenes: [],
        embeddedScenes: 0,
        whisperModel: "small",
        embedModel: "chinese-clip"
    )
}

// Closures are accepted as untyped throws because Swift Testing's #expect
// macro expansion loses typed-throws inference at the call site; the cast
// still fails the test loudly if a service ever throws the wrong error type.
private func captured<T>(
    _ body: () throws -> T
) -> MediaLibraryError? {
    do {
        _ = try body()
        return nil
    } catch let error as MediaLibraryError {
        return error
    } catch {
        Issue.record("expected MediaLibraryError, got \(String(describing: error))")
        return nil
    }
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

@Suite("Media library service")
// swiftlint:disable:next type_body_length
struct MediaLibraryTests {
    // MARK: - Pure mapping

    @Test("time ranges round to milliseconds, clamp negatives and reject empty spans")
    func mappingTimeRange() {
        let rounded = MediaLibraryMapping.timeRange(startSeconds: 1.2344, endSeconds: 2.5678)
        #expect(rounded?.start == time(1.234))
        #expect(rounded?.end == time(2.568))

        let clamped = MediaLibraryMapping.timeRange(startSeconds: -0.25, endSeconds: 0.5)
        #expect(clamped?.start == .zero)
        #expect(clamped?.end == time(0.5))

        #expect(MediaLibraryMapping.timeRange(startSeconds: 2.0, endSeconds: 2.0) == nil)
        #expect(MediaLibraryMapping.timeRange(startSeconds: 3.0, endSeconds: 2.0) == nil)
        #expect(MediaLibraryMapping.timeRange(startSeconds: 0.0001, endSeconds: 0.0002) == nil)
        #expect(MediaLibraryMapping.timeRange(startSeconds: .nan, endSeconds: 1) == nil)
        #expect(MediaLibraryMapping.timeRange(startSeconds: 0, endSeconds: .infinity) == nil)
    }

    @Test("asset ids normalize and resolve UUID strings")
    func mappingAssetIDs() throws {
        let uuid = UUID()
        let id = AssetID(rawValue: uuid)
        #expect(MediaLibraryMapping.assetKey("  \(uuid.uuidString) ") == uuid.uuidString.lowercased())
        #expect(MediaLibraryMapping.resolveAssetID(" \(uuid.uuidString) ") == id)
        #expect(MediaLibraryMapping.resolveAssetID("not-a-uuid") == nil)
        #expect(MediaLibraryMapping.resolveAssetID("") == nil)
    }

    @Test("matches rank by descending score and dedupe identical scene hits")
    func mapMatchesRanksAndDedupes() throws {
        let talk = try asset("talk.mov")
        let broll = try asset("broll.mov")
        let talkAnalysis = analysis(for: talk)
        let matches = [
            SemanticMatch(assetID: talk.id.description, sceneIndex: 2, start: 5, end: 8, score: 0.4),
            SemanticMatch(assetID: talk.id.description, sceneIndex: 0, start: 0, end: 4, score: 0.9),
            SemanticMatch(assetID: talk.id.description, sceneIndex: 0, start: 0, end: 4, score: 0.9),
            SemanticMatch(assetID: broll.id.description, sceneIndex: 1, start: 10, end: 12.5, score: 0.7),
            SemanticMatch(assetID: talk.id.description, sceneIndex: 3, start: 8, end: 9, score: 0.75),
            SemanticMatch(assetID: broll.id.description, sceneIndex: 9, start: 1, end: 2, score: .nan)
        ]
        let results = MediaLibraryMapping.mapMatches(
            matches,
            assets: [talk, broll],
            analyses: [talkAnalysis],
            topK: 5
        )
        #expect(results.count == 4)
        #expect(results.map(\.sceneIndex) == [0, 3, 1, 2])
        #expect(results.map(\.score) == [0.9, 0.75, 0.7, 0.4])

        let first = results[0]
        #expect(first.asset == talk.id)
        #expect(first.assetID == talk.id.description)
        #expect(first.path == "/media/talk.mov")
        #expect(first.displayName == "talk.mov")
        #expect(first.range?.start == .zero)
        #expect(first.range?.end == time(4))
        #expect(first.startSeconds == 0)
        #expect(first.endSeconds == 4)

        // No analysis path for broll: falls back to the asset's file path.
        let third = results[2]
        #expect(third.asset == broll.id)
        #expect(third.path == "/media/broll.mov")
        #expect(third.displayName == "broll.mov")
        #expect(third.range?.start == time(10))
        #expect(third.range?.end == time(12.5))

        let capped = MediaLibraryMapping.mapMatches(
            matches,
            assets: [talk, broll],
            analyses: [talkAnalysis],
            topK: 2
        )
        #expect(capped.map(\.sceneIndex) == [0, 3])
        #expect(MediaLibraryMapping.mapMatches(matches, topK: 0).isEmpty)
    }

    @Test("ties preserve sidecar order and unknown assets keep raw ids")
    func mapMatchesTieOrderAndUnknownAsset() {
        let matches = [
            SemanticMatch(assetID: "ghost-asset", sceneIndex: 5, start: 4, end: 6, score: 0.8),
            SemanticMatch(assetID: "ghost-asset", sceneIndex: 2, start: 1, end: 2, score: 0.8)
        ]
        let results = MediaLibraryMapping.mapMatches(matches, topK: 5)
        #expect(results.map(\.sceneIndex) == [5, 2])
        #expect(results[0].asset == nil)
        #expect(results[0].assetID == "ghost-asset")
        #expect(results[0].path == nil)
        #expect(results[0].displayName == nil)
        #expect(results[0].range?.start == time(4))
        #expect(results[0].range?.end == time(6))

        // Even without a parsed UUID, a syntactically valid range is kept.
        let parsed = MediaLibraryMapping.mapMatches(
            [SemanticMatch(assetID: "ghost-asset", sceneIndex: 0, start: -1, end: 0.5, score: 1)],
            topK: 1
        )
        #expect(parsed[0].range?.start == .zero)
        #expect(parsed[0].range?.end == time(0.5))
    }

    // MARK: - Indexing, search, transcripts

    @Test("index analyzes each asset in order and registers results for search")
    func indexAnalyzesAndRegisters() throws {
        let main = try asset("talk.mov")
        let broll = try asset("broll.mov")
        let fake = FakeSemanticClient()
        fake.analyses[MediaLibraryMapping.assetKey(main.id.description)] = analysis(for: main)
        fake.analyses[MediaLibraryMapping.assetKey(broll.id.description)] = analysis(for: broll)
        let service = MediaLibraryService(client: fake)

        let analyses = try service.index(assets: [main, broll])
        #expect(analyses.count == 2)
        #expect(analyses.map(\.assetID) == [main.id.description, broll.id.description])
        #expect(fake.analyzeCalls == [
            .init(assetID: main.id, path: main.url, transcribe: true, embed: true),
            .init(assetID: broll.id, path: broll.url, transcribe: true, embed: true)
        ])
        #expect(try service.index(assets: []).isEmpty)
        #expect(fake.analyzeCalls.count == 2)

        // Search resolves the asset registered by indexing, without a prior constructor list.
        fake.matches = [
            SemanticMatch(assetID: main.id.description, sceneIndex: 1, start: 2, end: 3.5, score: 0.88),
            SemanticMatch(assetID: "unregistered-uuid", sceneIndex: 0, start: 0, end: 1, score: 0.5)
        ]
        let results = try service.search(query: "  城市 夜景  ", topK: 3)
        #expect(fake.searchCalls == [.init(query: "城市 夜景", topK: 3, excluding: [])])
        #expect(results.map(\.score) == [0.88, 0.5])
        #expect(results[0].asset == main.id)
        #expect(results[0].displayName == "talk.mov")
        #expect(results[0].path == "/media/talk.mov")
        #expect(results[0].range?.start == time(2))
        #expect(results[0].range?.end == time(3.5))
        #expect(results[1].asset == nil)

        _ = try service.search(query: "地铁", topK: 2, excluding: [broll.id])
        #expect(fake.searchCalls.last == .init(query: "地铁", topK: 2, excluding: [broll.id]))
    }

    @Test("silent B-roll is re-analyzed without transcription during index")
    func indexFallsBackForSilentAssets() throws {
        let broll = try asset("broll.mov")
        let fake = FakeSemanticClient()
        fake.transcribeError = SemanticError.server(
            code: "no_audio",
            message: "broll.mov has no audio track"
        )
        fake.analyses[MediaLibraryMapping.assetKey(broll.id.description)] = analysis(for: broll)
        let service = MediaLibraryService(client: fake)

        let analyses = try service.index(assets: [broll])
        #expect(analyses.map(\.assetID) == [broll.id.description])
        #expect(fake.analyzeCalls == [
            .init(assetID: broll.id, path: broll.url, transcribe: true, embed: true),
            .init(assetID: broll.id, path: broll.url, transcribe: false, embed: true)
        ])

        // A transcript-only request has no visual fallback and stays typed.
        #expect(
            captured { try service.transcript(assetID: broll.id) }
                == .analysisFailed(assetID: broll.id.description, code: "no_audio", message: "broll.mov has no audio track")
        )
    }

    @Test("search validates query and topK before contacting the sidecar")
    func searchValidation() throws {
        let fake = FakeSemanticClient()
        let service = MediaLibraryService(client: fake)
        #expect(captured { try service.search(query: "   ") } == .invalidArgument("Search query must not be empty."))
        #expect(captured { try service.search(query: "x", topK: 0) } == .invalidArgument("topK must be between 1 and 50."))
        #expect(captured { try service.search(query: "x", topK: 51) } == .invalidArgument("topK must be between 1 and 50."))
        let long = String(repeating: "字", count: MediaLibraryMapping.maxQueryLength + 1)
        #expect(captured { try service.search(query: long) } == .invalidArgument("Search query must be at most 500 characters."))
        #expect(fake.searchCalls.isEmpty)
    }

    @Test("transcript fetches transcription without embedding for registered assets")
    func transcriptLookup() throws {
        let main = try asset("talk.mov")
        let words = [
            SemanticWord(start: 0.0, end: 0.4, text: "你好"),
            SemanticWord(start: 0.5, end: 0.9, text: "世界")
        ]
        let fake = FakeSemanticClient()
        fake.analyses[MediaLibraryMapping.assetKey(main.id.description)] = analysis(for: main, words: words)
        let service = MediaLibraryService(client: fake, assets: [main])

        // Unknown asset is rejected locally, before any sidecar call.
        let unknownID = AssetID()
        if case .invalidArgument = captured({ try service.transcript(assetID: unknownID) }) {
            // expected
        } else {
            Issue.record("expected invalidArgument for an unregistered asset")
        }
        #expect(fake.analyzeCalls.isEmpty)

        let result = try service.transcript(assetID: main.id)
        #expect(result.assetID == main.id.description)
        #expect(result.transcript.first?.words.map(\.text) == ["你好", "世界"])
        #expect(fake.analyzeCalls == [
            .init(assetID: main.id, path: main.url, transcribe: true, embed: false)
        ])

        // Registering via the asset overload makes the lookup work.
        let other = try asset("broll.mov")
        fake.analyses[MediaLibraryMapping.assetKey(other.id.description)] = analysis(for: other)
        let fetched = try service.transcript(asset: other)
        #expect(fetched.assetID == other.id.description)
        #expect(fake.analyzeCalls.last == .init(assetID: other.id, path: other.url, transcribe: true, embed: false))
    }

    // MARK: - Timeline convenience

    private func editedProject(for main: MediaAsset) throws -> (Project, Sequence) {
        let clip = try Clip(
            assetID: main.id,
            sourceRange: try TimeRange(start: time(0.2), end: time(1.2)),
            destRange: try TimeRange(start: time(0), end: time(1.0))
        )
        let track = try Track(kind: .video, clips: [clip])
        let sequence = try Sequence(name: "Main", tracks: [track])
        let project = try Project(
            frameRate: try RationalTime(num: 30, den: 1),
            sequences: [sequence]
        )
        return (project, sequence)
    }

    @Test("timeline transcript resolves through the service and drops trimmed words")
    func timelineTranscriptThroughService() throws {
        let main = try asset("talk.mov")
        let words = [
            SemanticWord(start: 0.0, end: 0.4, text: "你好"),
            SemanticWord(start: 0.5, end: 0.9, text: "世界"),
            SemanticWord(start: 1.0, end: 1.4, text: "再见")
        ]
        let fake = FakeSemanticClient()
        fake.analyses[MediaLibraryMapping.assetKey(main.id.description)] = analysis(for: main, words: words)
        let service = MediaLibraryService(client: fake, assets: [main])
        let (project, _) = try editedProject(for: main)

        let transcript = try service.timelineTranscript(project: project)
        #expect(transcript.words.map(\.text) == ["你好", "世界", "再见"])
        #expect(transcript.words.map(\.destinationStart) == [time(0), time(0.3), time(0.8)])
        #expect(transcript.words.map(\.destinationEnd) == [time(0.2), time(0.7), time(1.0)])
        #expect(transcript.words.map(\.isClipped) == [true, false, true])
        #expect(transcript.segments.count == 1)
        #expect(transcript.segments[0].text == "你好世界再见")
        #expect(transcript.segments[0].isClipped)
        // Transcript-only work must not trigger visual embedding.
        #expect(fake.analyzeCalls == [
            .init(assetID: main.id, path: main.url, transcribe: true, embed: false)
        ])
    }

    @Test("timeline transcript accepts caller-supplied analyses without touching the sidecar")
    func timelineTranscriptSuppliedAnalyses() throws {
        let main = try asset("talk.mov")
        let fake = FakeSemanticClient()
        let service = MediaLibraryService(client: fake)
        let (project, _) = try editedProject(for: main)
        let words = [
            SemanticWord(start: 0.2, end: 0.4, text: "你好"),
            SemanticWord(start: 0.5, end: 0.9, text: "世界")
        ]

        let transcript = try service.timelineTranscript(
            project: project,
            analyses: [analysis(for: main, words: words)]
        )
        #expect(transcript.words.map(\.text) == ["你好", "世界"])
        #expect(transcript.words.map(\.destinationStart) == [time(0), time(0.3)])
        #expect(transcript.words.map(\.destinationEnd) == [time(0.2), time(0.7)])
        #expect(transcript.words.map(\.isClipped) == [false, false])
        #expect(fake.analyzeCalls.isEmpty)

        let error = capturedTranscript {
            try service.timelineTranscript(
                project: project,
                sequenceID: SequenceID(),
                analyses: [analysis(for: main, words: words)]
            )
        }
        if case .sequenceNotFound = error {
            // expected
        } else {
            Issue.record("expected sequenceNotFound, got \(String(describing: error))")
        }
    }

    @Test("silent timeline clips become an empty transcript instead of a failure")
    func timelineTranscriptSilentClip() throws {
        let broll = try asset("broll.mov")
        let fake = FakeSemanticClient()
        fake.transcribeError = SemanticError.server(
            code: "no_audio",
            message: "broll.mov has no audio track"
        )
        let service = MediaLibraryService(client: fake, assets: [broll])
        let (project, _) = try editedProject(for: broll)

        let transcript = try service.timelineTranscript(project: project)
        #expect(transcript.isEmpty)
    }

    @Test("timeline transcript fails clearly when the project references an unregistered asset")
    func timelineTranscriptUnregisteredAsset() throws {
        let main = try asset("talk.mov")
        let fake = FakeSemanticClient()
        fake.analyses[MediaLibraryMapping.assetKey(main.id.description)] = analysis(for: main)
        let service = MediaLibraryService(client: fake)
        let (project, _) = try editedProject(for: main)

        let error = captured { try service.timelineTranscript(project: project) }
        if case .invalidArgument = error {
            #expect(fake.analyzeCalls.isEmpty)
        } else {
            Issue.record("expected invalidArgument, got \(String(describing: error))")
        }
    }

    // MARK: - Status and error mapping

    @Test("status returns sidecar counters")
    func statusCounters() throws {
        let fake = FakeSemanticClient()
        let service = MediaLibraryService(client: fake)
        let status = try service.status()
        #expect(status == SemanticStatus(version: "0.1.0", indexedAssets: 2, indexedScenes: 5))
        #expect(fake.statusCalls == 1)
    }

    @Test("model, asset, search and transport failures map to typed errors")
    func errorMapping() throws {
        let main = try asset("talk.mov")
        let fake = FakeSemanticClient()
        let service = MediaLibraryService(client: fake, assets: [main])

        fake.analyzeError = SemanticError.server(code: "embedding_failed", message: "clip failed")
        #expect(captured { try service.index(assets: [main]) } == .modelFailure(code: "embedding_failed", message: "clip failed"))

        fake.analyzeError = SemanticError.server(code: "internal_error", message: "model crashed")
        #expect(captured { try service.index(assets: [main]) } == .modelFailure(code: "internal_error", message: "model crashed"))

        fake.analyzeError = SemanticError.server(code: "asset_not_found", message: "missing file")
        #expect(
            captured { try service.index(assets: [main]) }
                == .analysisFailed(assetID: main.id.description, code: "asset_not_found", message: "missing file")
        )

        fake.analyzeError = SemanticError.transport("socket closed")
        #expect(captured { try service.transcript(assetID: main.id) } == .sidecarUnavailable("socket closed"))

        fake.searchError = SemanticError.server(code: "invalid_query", message: "bad query")
        #expect(captured { try service.search(query: "x") } == .searchFailed(code: "invalid_query", message: "bad query"))

        fake.searchError = SemanticError.unavailable("sidecar offline")
        #expect(captured { try service.search(query: "x") } == .sidecarUnavailable("sidecar offline"))

        fake.searchError = SemanticError.decoding("unexpected token")
        #expect(captured { try service.search(query: "x") } == .invalidResponse("unexpected token"))

        // internal_error is also how a model load failure surfaces, so it is
        // typed as a model failure ahead of the per-operation mapping.
        fake.statusError = SemanticError.server(code: "internal_error", message: "boom")
        #expect(captured { try service.status() } == .modelFailure(code: "internal_error", message: "boom"))
        fake.statusError = SemanticError.server(code: "busy", message: "later")
        #expect(captured { try service.status() } == .sidecarUnavailable("busy: later"))
    }

    @Test("disabling repository lookup surfaces repositoryNotFound before launch")
    func missingRepository() {
        let service = MediaLibraryService(
            configuration: .init(locateRepository: false, reuseRunningSidecar: false)
        )
        #expect(captured { try service.status() } == .repositoryNotFound)
    }

    @Test("errors carry readable messages")
    func errorMessages() {
        #expect(MediaLibraryError.repositoryNotFound.message.contains("repository"))
        #expect(MediaLibraryError.modelFailure(code: "embedding_failed", message: "clip failed").message.contains("embedding_failed"))
        #expect(MediaLibraryError.analysisFailed(assetID: "a", code: "c", message: "m").message.contains("a"))
    }
}

// MARK: - Real sidecar smoke

private let semanticSmokeEnabled = ProcessInfo.processInfo.environment["NLE_SEMANTIC_SMOKE"] == "1"

/// Opt-in end-to-end check against the local Python sidecar and the cached
/// whisper-small / Chinese-CLIP models. Run with `NLE_SEMANTIC_SMOKE=1`.
@Suite("Media library smoke", .enabled(if: semanticSmokeEnabled))
struct MediaLibrarySmokeTests {
    @Test("real sidecar indexes cached media, searches, transcribes and maps a timeline")
    // swiftlint:disable:next function_body_length
    func realSidecarEndToEnd() throws {
        let root = try #require(SemanticSidecar.locateRepoRoot(), "cannot locate repo root from cwd")
        let fileManager = FileManager.default
        let talkURL = root.appendingPathComponent("tools/.cache/p2-media/p2-talk.mov")
        let brollURL = root.appendingPathComponent("tools/.cache/p1-media/p1-shot-1.mov")
        try #require(fileManager.fileExists(atPath: talkURL.path), "run tools/demo/make-p2-media.swift first")
        try #require(fileManager.fileExists(atPath: brollURL.path), "run tools/demo/make-p1-media.swift first")
        let zero = RationalTime.zero
        let three = try #require(EditTime.time(seconds: 3, denominator: 1_000))
        let talk = MediaAsset(
            id: AssetID(),
            url: talkURL,
            duration: try #require(EditTime.time(seconds: 8, denominator: 1_000)),
            displayName: "p2-talk.mov"
        )
        let broll = MediaAsset(
            id: AssetID(),
            url: brollURL,
            duration: try #require(EditTime.time(seconds: 4, denominator: 1_000)),
            displayName: "p1-shot-1.mov"
        )
        let service = MediaLibraryService(assets: [talk, broll], repoRoot: root)
        defer { service.shutdown() }

        let status = try service.status()
        #expect(!status.version.isEmpty)

        let analyses = try service.index(assets: [talk, broll])
        #expect(analyses.map(\.assetID) == [talk.id.description, broll.id.description])
        #expect(analyses[0].transcript.contains { !$0.words.isEmpty })
        #expect(analyses[1].embeddedScenes > 0)

        let hits = try service.search(query: "城市夜景", topK: 3)
        #expect(!hits.isEmpty)
        #expect(hits.allSatisfy { $0.asset == talk.id || $0.asset == broll.id })
        #expect(hits.allSatisfy { $0.path == talkURL.path || $0.path == brollURL.path })
        #expect(hits.allSatisfy { match in match.range.map { $0.start < $0.end } ?? true })
        #expect(hits.map(\.score) == hits.map(\.score).sorted(by: >))
        let brollHits = try service.search(query: "城市夜景", topK: 5, excluding: [talk.id])
        #expect(brollHits.allSatisfy { $0.asset == broll.id })

        let transcript = try service.transcript(assetID: talk.id)
        #expect(transcript.transcript.contains { !$0.words.isEmpty })

        let clip = try Clip(
            assetID: talk.id,
            sourceKind: .video,
            sourceRange: try TimeRange(start: zero, end: three),
            destRange: try TimeRange(start: zero, end: three)
        )
        let track = try Track(kind: .video, name: "Talk", clips: [clip])
        let sequence = try Sequence(name: "Main", tracks: [track])
        let project = try Project(frameRate: try RationalTime(num: 30, den: 1), sequences: [sequence])
        let timeline = try service.timelineTranscript(project: project)
        #expect(!timeline.words.isEmpty)
        #expect(timeline.words.allSatisfy { $0.destinationEnd <= three })
        let captions = TranscriptCaptionPlanner.captions(for: timeline)
        #expect(!captions.isEmpty)
        #expect(captions.allSatisfy { caption in caption.destinationRange.end <= three })
    }
}
