import Foundation
import TimelineCore

/// Minimal sidecar surface; `SemanticClient` conforms, tests inject a script.
public protocol MediaLibrarySemanticClient: AnyObject {
    func analyze(
        assetID: AssetID,
        path: URL,
        transcribe: Bool,
        embed: Bool
    ) throws -> SemanticAnalysis
    func search(
        query: String,
        topK: Int,
        excluding assetIDs: [AssetID]
    ) throws -> [SemanticMatch]
    func status() throws -> SemanticStatus
    func ping() throws
}

extension SemanticClient: MediaLibrarySemanticClient {}

/// Optional speaker-diarization surface. Kept separate from the base client
/// protocol so existing injected transcript clients keep compiling.
public protocol MediaLibraryDiarizationClient: AnyObject {
    func diarize(
        assetID: AssetID?,
        path: URL,
        maxSpeakers: Int,
        numSpeakers: Int?
    ) throws -> SpeakerDiarization
}

extension SemanticClient: MediaLibraryDiarizationClient {}

/// High-level local semantic library: starts or reuses the Python sidecar,
/// analyzes assets (whisper-small + Chinese-CLIP embeddings), searches the
/// visual index and maps hits back to timeline assets. The server serves one
/// connection at a time, so each operation opens a short-lived client. A
/// sidecar this service launched is stopped by `shutdown()`/`deinit`; an
/// already-running one is reused and left running.
public final class MediaLibraryService: @unchecked Sendable { // swiftlint:disable:this type_body_length
    public struct Configuration: Sendable {
        /// Assets registered up front for id/path resolution.
        public var assets: [MediaAsset]
        /// Explicit repo root; nil autodetects via `SemanticSidecar.locateRepoRoot`.
        public var repoRoot: URL?
        /// When false, a nil `repoRoot` yields `.repositoryNotFound`.
        public var locateRepository: Bool
        /// Reuse a sidecar already listening on the repo's socket.
        public var reuseRunningSidecar: Bool

        public init(
            assets: [MediaAsset] = [],
            repoRoot: URL? = nil,
            locateRepository: Bool = true,
            reuseRunningSidecar: Bool = true
        ) {
            self.assets = assets
            self.repoRoot = repoRoot
            self.locateRepository = locateRepository
            self.reuseRunningSidecar = reuseRunningSidecar
        }
    }

    private let lock = NSLock()
    private let configuration: Configuration
    private let injectedClient: (any MediaLibrarySemanticClient)?
    private var registry: MediaLibraryAssetRegistry
    private var ownSidecar: SemanticSidecar?

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
        self.injectedClient = nil
        self.registry = MediaLibraryAssetRegistry(assets: configuration.assets)
    }

    public convenience init(assets: [MediaAsset] = [], repoRoot: URL? = nil) {
        self.init(configuration: Configuration(assets: assets, repoRoot: repoRoot))
    }

    /// Injected-client initializer for tests and hosts that own the sidecar.
    /// The service never launches or stops a sidecar in this mode.
    public init(client: any MediaLibrarySemanticClient, assets: [MediaAsset] = []) {
        self.configuration = Configuration(assets: assets)
        self.injectedClient = client
        self.registry = MediaLibraryAssetRegistry(assets: assets)
    }

    deinit {
        ownSidecar?.stop()
    }

    /// Stops only a self-launched sidecar; reused/injected clients stay alive.
    public func shutdown() {
        lock.lock()
        defer { lock.unlock() }
        ownSidecar?.stop()
        ownSidecar = nil
    }

    // MARK: - Assets

    /// Registers assets for id/path resolution without contacting the sidecar.
    public func register(assets: [MediaAsset]) {
        lock.lock()
        defer { lock.unlock() }
        registry.register(assets: assets)
    }

    /// Analyzes assets in order with transcription and embedding both on.
    /// Silent B-roll (no audio track) is retried without transcription so its
    /// scenes still reach the visual index instead of failing the whole import.
    @discardableResult
    public func index(
        assets: [MediaAsset],
        transcribe: Bool = true,
        embed: Bool = true
    ) throws(MediaLibraryError) -> [SemanticAnalysis] {
        lock.lock()
        defer { lock.unlock() }
        registry.register(assets: assets)
        guard !assets.isEmpty else { return [] }
        return try withClient { client throws(MediaLibraryError) -> [SemanticAnalysis] in
            var analyses: [SemanticAnalysis] = []
            for asset in assets {
                let analysis = try Self.analyzeAsset(
                    client: client,
                    asset: asset,
                    transcribe: transcribe,
                    embed: embed
                )
                registry.register(analysis)
                analyses.append(analysis)
            }
            return analyses
        }
    }

    // MARK: - Search

    /// Natural-language search; hits are ranked and mapped to assets/ranges.
    public func search(
        query: String,
        topK: Int = 5,
        excluding assetIDs: [AssetID] = []
    ) throws(MediaLibraryError) -> [MediaLibraryMatch] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            throw .invalidArgument("Search query must not be empty.")
        }
        guard normalized.count <= MediaLibraryMapping.maxQueryLength else {
            throw .invalidArgument(
                "Search query must be at most \(MediaLibraryMapping.maxQueryLength) characters."
            )
        }
        guard (1...MediaLibraryMapping.maxTopK).contains(topK) else {
            throw .invalidArgument(
                "topK must be between 1 and \(MediaLibraryMapping.maxTopK)."
            )
        }
        lock.lock()
        defer { lock.unlock() }
        let matches = try withClient { client throws(MediaLibraryError) -> [SemanticMatch] in
            do {
                return try client.search(
                    query: normalized,
                    topK: topK,
                    excluding: assetIDs
                )
            } catch {
                throw Self.map(error, operation: .search)
            }
        }
        return MediaLibraryMapping.mapMatches(
            matches,
            assets: registry.assets,
            analyses: registry.analyses,
            topK: topK
        )
    }

    // MARK: - Transcripts

    /// Registered asset's analysis without embedding work (cached data is kept).
    public func transcript(
        assetID: AssetID,
        transcribe: Bool = true
    ) throws(MediaLibraryError) -> SemanticAnalysis {
        lock.lock()
        defer { lock.unlock() }
        guard let asset = registry.asset(for: assetID) else {
            throw .invalidArgument(
                "Unknown asset \(assetID.description); register it before requesting its transcript."
            )
        }
        return try withClient { client throws(MediaLibraryError) -> SemanticAnalysis in
            do {
                let analysis = try client.analyze(
                    assetID: asset.id,
                    path: asset.url,
                    transcribe: transcribe,
                    embed: false
                )
                registry.register(analysis)
                return analysis
            } catch {
                throw Self.map(error, operation: .analyze(assetID: asset.id.description))
            }
        }
    }

    /// Registers an asset and fetches its transcript in one call.
    public func transcript(
        asset: MediaAsset,
        transcribe: Bool = true
    ) throws(MediaLibraryError) -> SemanticAnalysis {
        register(assets: [asset])
        return try transcript(assetID: asset.id, transcribe: transcribe)
    }

    /// Builds the timeline transcript from caller-supplied analyses.
    public func timelineTranscript(
        project: Project,
        sequenceID: SequenceID? = nil,
        analyses: [SemanticAnalysis],
        options: TimelineTranscriptOptions = .default
    ) throws(TimelineTranscriptError) -> TimelineTranscript {
        try TimelineTranscriptService.timelineTranscript(
            project: project,
            sequenceID: sequenceID,
            analyses: analyses,
            options: options
        )
    }

    /// Timeline-agent path: resolves the sequence, fetches cached transcripts
    /// for each registered referenced asset and maps the surviving words.
    public func timelineTranscript(
        project: Project,
        sequenceID: SequenceID? = nil,
        options: TimelineTranscriptOptions = .default
    ) throws(MediaLibraryError) -> TimelineTranscript {
        let sequence: Sequence
        let assetIDs: [AssetID]
        do {
            sequence = try TimelineTranscriptService.resolveSequence(
                in: project,
                sequenceID: sequenceID
            )
            assetIDs = TimelineTranscriptService.referencedAssetIDs(in: sequence)
        } catch {
            throw .transcriptFailed(error.message)
        }
        var analyses: [SemanticAnalysis] = []
        for assetID in assetIDs {
            do {
                analyses.append(try transcript(assetID: assetID))
            } catch .analysisFailed(_, let code, _) where code == "no_audio" || code == "unreadable" {
                // Silent B-roll and unreadable audio are ordinary timeline
                // material; they have no words, not a broken transcript.
            }
        }
        do {
            return try TimelineTranscriptService.timelineTranscript(
                sequence: sequence,
                analyses: analyses,
                options: options
            )
        } catch {
            throw .transcriptFailed(error.message)
        }
    }

    // MARK: - Speaker diarization

    /// Runs the sidecar's local speaker diarization baseline for one asset.
    /// The audio file is read directly by the local sidecar; nothing leaves
    /// this machine and the timeline is never modified.
    public func diarize(
        asset: MediaAsset,
        maxSpeakers: Int = 4,
        numSpeakers: Int? = nil
    ) throws(MediaLibraryError) -> SpeakerDiarization {
        guard (1...8).contains(maxSpeakers) else {
            throw .invalidArgument("maxSpeakers must be between 1 and 8.")
        }
        if let numSpeakers {
            guard (1...8).contains(numSpeakers), numSpeakers <= maxSpeakers else {
                throw .invalidArgument("numSpeakers must be within 1...maxSpeakers.")
            }
        }
        lock.lock()
        defer { lock.unlock() }
        registry.register(assets: [asset])
        return try withClient { client throws(MediaLibraryError) -> SpeakerDiarization in
            guard let diarizer = client as? any MediaLibraryDiarizationClient else {
                throw .modelFailure(
                    code: "diarize_unavailable",
                    message: "当前语义客户端不支持说话人分离。"
                )
            }
            do {
                return try diarizer.diarize(
                    assetID: asset.id,
                    path: asset.url,
                    maxSpeakers: maxSpeakers,
                    numSpeakers: numSpeakers
                )
            } catch {
                throw Self.map(error, operation: .analyze(assetID: asset.id.description))
            }
        }
    }

    // MARK: - Status

    /// Sidecar version and index counters.
    public func status() throws(MediaLibraryError) -> SemanticStatus {
        lock.lock()
        defer { lock.unlock() }
        return try withClient { client throws(MediaLibraryError) -> SemanticStatus in
            do {
                return try client.status()
            } catch {
                throw Self.map(error, operation: .status)
            }
        }
    }

    // MARK: - Sidecar lifecycle

    private func withClient<T>(
        _ body: (any MediaLibrarySemanticClient) throws(MediaLibraryError) -> T
    ) throws(MediaLibraryError) -> T {
        if let injectedClient {
            return try body(injectedClient)
        }
        return try body(try activeClient())
    }

    /// Caller holds `lock`. Short-lived client for the owned or existing sidecar.
    private func activeClient() throws(MediaLibraryError) -> SemanticClient {
        if ownSidecar != nil {
            do {
                return try clientForOwnSidecar()
            } catch {
                ownSidecar?.stop()
                ownSidecar = nil
            }
        }
        let root = try resolveRepoRoot()
        let sidecar = SemanticSidecar(repoRoot: root)
        if configuration.reuseRunningSidecar, let existing = try? SemanticClient(socketPath: sidecar.socketPath) {
            if (try? existing.ping()) != nil {
                return existing
            }
        }
        do {
            try sidecar.start()
        } catch let error as SemanticSidecarError {
            throw Self.mapLaunch(error)
        } catch {
            throw .sidecarLaunchFailed(error.localizedDescription)
        }
        ownSidecar = sidecar
        return try clientForOwnSidecar()
    }

    private func clientForOwnSidecar() throws(MediaLibraryError) -> SemanticClient {
        guard let ownSidecar else {
            throw .sidecarUnavailable("No running sidecar.")
        }
        do {
            return try SemanticClient(socketPath: ownSidecar.socketPath)
        } catch {
            throw .sidecarUnavailable(
                "Could not connect to the semantic sidecar: \(error.localizedDescription)"
            )
        }
    }

    private func resolveRepoRoot() throws(MediaLibraryError) -> URL {
        if let configured = configuration.repoRoot {
            return configured
        }
        guard
            configuration.locateRepository,
            let located = SemanticSidecar.locateRepoRoot()
        else {
            throw .repositoryNotFound
        }
        return located
    }

}
