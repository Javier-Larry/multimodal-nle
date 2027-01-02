import EditTools
import Foundation
import TimelineCore

/// Typed failures of the media-library layer.
///
/// Sidecar transport faults, asset-level analysis errors and model failures
/// stay distinct so callers (tools, UI, CLI) can decide whether to retry,
/// report the bad asset, or tell the user the local model is unavailable.
public enum MediaLibraryError: Error, Equatable, Sendable {
    /// Repo root could not be located, so the sidecar cannot be launched.
    case repositoryNotFound
    /// The repo root has no `services/semantic/pyproject.toml`.
    case servicesMissing(String)
    /// The sidecar process could not be spawned.
    case sidecarLaunchFailed(String)
    /// The sidecar was spawned but never answered `ping` in time.
    case sidecarNotReady(String)
    /// Socket connection or transport failed.
    case sidecarUnavailable(String)
    /// The sidecar answered with a payload that could not be decoded.
    case invalidResponse(String)
    /// The local embedding/whisper model failed (`embedding_failed`, `internal_error`).
    case modelFailure(code: String, message: String)
    /// An individual asset could not be analyzed (`not_found`, `invalid_path`, `no_audio`, `unreadable`).
    case analysisFailed(assetID: String, code: String, message: String)
    /// The sidecar rejected a search request (other than a model failure).
    case searchFailed(code: String, message: String)
    /// A timeline transcript could not be built from the project.
    case transcriptFailed(String)
    /// Caller supplied an empty query, out-of-range `topK`, or unknown asset.
    case invalidArgument(String)

    public var message: String {
        switch self {
        case .repositoryNotFound:
            "Could not locate the repository root for the semantic sidecar."
        case let .servicesMissing(path):
            "Semantic sidecar services are missing at \(path)."
        case let .sidecarLaunchFailed(text):
            "Failed to launch the semantic sidecar: \(text)."
        case let .sidecarNotReady(text):
            "Semantic sidecar did not become ready: \(text)."
        case let .sidecarUnavailable(text):
            "Semantic sidecar is unavailable: \(text)."
        case let .invalidResponse(text):
            "Semantic sidecar returned an invalid response: \(text)."
        case let .modelFailure(code, message):
            "Semantic model failed (\(code)): \(message)."
        case let .analysisFailed(assetID, code, message):
            "Analyzing asset \(assetID) failed (\(code)): \(message)."
        case let .searchFailed(code, message):
            "Semantic search failed (\(code)): \(message)."
        case let .transcriptFailed(text):
            "Building the timeline transcript failed: \(text)."
        case let .invalidArgument(text):
            text
        }
    }
}

extension MediaLibraryError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .repositoryNotFound:
            "找不到本机语义 sidecar 的仓库目录。"
        case .servicesMissing:
            "找不到 services/semantic，无法启动本机语义 sidecar。"
        case let .sidecarLaunchFailed(text):
            "无法启动本机语义 sidecar：\(text)"
        case let .sidecarNotReady(text):
            "本机语义 sidecar 未就绪：\(text)"
        case let .sidecarUnavailable(text):
            "无法连接本机语义 sidecar：\(text)"
        case let .invalidResponse(text):
            "本机语义 sidecar 返回了无法解析的响应：\(text)"
        case let .modelFailure(code, message):
            "本机语义模型失败（\(code)）：\(message)"
        case let .analysisFailed(assetID, code, message):
            "分析素材 \(assetID) 失败（\(code)）：\(message)"
        case let .searchFailed(code, message):
            "语义搜索失败（\(code)）：\(message)"
        case let .transcriptFailed(text):
            "生成时间线转写失败：\(text)"
        case let .invalidArgument(text):
            text
        }
    }
}

/// One ranked semantic search hit mapped back onto the editing library.
///
/// `asset`/`path`/`displayName` are resolved from assets registered with the
/// service (init or `index(assets:)`) or from previously returned analyses.
/// `range` is the scene window on the destination timeline: it is non-nil for
/// well-formed sidecar bounds and nil only when the sidecar returned
/// non-finite or inverted bounds.
public struct MediaLibraryMatch: Codable, Hashable, Sendable {
    public let assetID: String
    public let asset: AssetID?
    public let path: String?
    public let displayName: String?
    public let sceneIndex: Int
    public let startSeconds: Double
    public let endSeconds: Double
    public let score: Double
    public let range: TimeRange?

    public init(
        assetID: String,
        asset: AssetID? = nil,
        path: String? = nil,
        displayName: String? = nil,
        sceneIndex: Int,
        startSeconds: Double,
        endSeconds: Double,
        score: Double,
        range: TimeRange? = nil
    ) {
        self.assetID = assetID
        self.asset = asset
        self.path = path
        self.displayName = displayName
        self.sceneIndex = sceneIndex
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.score = score
        self.range = range
    }
}

/// In-memory asset/analysis directory used to map sidecar results back to
/// local assets. Nothing is persisted: the sidecar owns its own cache.
struct MediaLibraryAssetRegistry: Sendable {
    private var assetsByKey: [String: MediaAsset] = [:]
    private var analysesByKey: [String: SemanticAnalysis] = [:]

    init(assets: [MediaAsset] = []) {
        register(assets: assets)
    }

    var assets: [MediaAsset] {
        Array(assetsByKey.values)
    }

    var analyses: [SemanticAnalysis] {
        Array(analysesByKey.values)
    }

    mutating func register(assets newAssets: [MediaAsset]) {
        for asset in newAssets {
            assetsByKey[MediaLibraryMapping.assetKey(asset.id.description)] = asset
        }
    }

    mutating func register(_ analysis: SemanticAnalysis) {
        analysesByKey[MediaLibraryMapping.assetKey(analysis.assetID)] = analysis
    }

    func asset(for assetID: AssetID) -> MediaAsset? {
        assetsByKey[MediaLibraryMapping.assetKey(assetID.description)]
    }
}

/// Pure mapping and selection rules for library results, kept separate from
/// sidecar lifecycle so they can be unit-tested without a running model.
public enum MediaLibraryMapping {
    public static let timeDenominator: Int64 = 1_000
    public static let maxTopK = 50
    public static let maxQueryLength = 500

    /// Normalizes a sidecar asset identifier for dictionary lookups.
    public static func assetKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Parses a sidecar asset id into a timeline `AssetID` when it is a UUID.
    public static func resolveAssetID(_ raw: String) -> AssetID? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: trimmed) else { return nil }
        return AssetID(rawValue: uuid)
    }

    /// Converts sidecar scene seconds into a timeline `TimeRange`, rounding at
    /// millisecond precision. Returns nil for non-finite, empty or
    /// unrepresentable bounds.
    public static func timeRange(
        startSeconds: Double,
        endSeconds: Double,
        denominator: Int64 = timeDenominator
    ) -> TimeRange? {
        guard startSeconds.isFinite, endSeconds.isFinite, endSeconds > startSeconds else {
            return nil
        }
        let clampedStart = max(0, startSeconds)
        guard
            let start = EditTime.time(seconds: clampedStart, denominator: denominator),
            let end = EditTime.time(seconds: endSeconds, denominator: denominator),
            start < end
        else {
            return nil
        }
        return try? TimeRange(start: start, end: end)
    }

    /// Ranks raw sidecar matches, resolves their asset identity/path/range and
    /// returns at most `topK` results. Malformed duplicates are dropped and the
    /// remaining hits are ordered by descending score with the sidecar order
    /// preserved for ties.
    public static func mapMatches(
        _ matches: [SemanticMatch],
        assets: [MediaAsset] = [],
        analyses: [SemanticAnalysis] = [],
        topK: Int = 5
    ) -> [MediaLibraryMatch] {
        guard topK > 0 else { return [] }
        let assetsByKey = Dictionary(
            assets.map { (assetKey($0.id.description), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let pathsByKey = Dictionary(
            analyses.map { (assetKey($0.assetID), $0.path) },
            uniquingKeysWith: { _, latest in latest }
        )
        let ranked = matches.enumerated()
            .filter { $0.element.score.isFinite }
            .sorted { lhs, rhs in
                if lhs.element.score != rhs.element.score {
                    return lhs.element.score > rhs.element.score
                }
                return lhs.offset < rhs.offset
            }
        var seenKeys = Set<String>()
        var results: [MediaLibraryMatch] = []
        for (_, match) in ranked {
            let key = assetKey(match.assetID)
            let dedupeKey = "\(key)#\(match.sceneIndex)#\(match.start)#\(match.end)"
            guard seenKeys.insert(dedupeKey).inserted else { continue }
            let asset = assetsByKey[key]
            let path = pathsByKey[key] ?? asset?.url.path
            results.append(
                MediaLibraryMatch(
                    assetID: match.assetID,
                    asset: resolveAssetID(match.assetID) ?? asset?.id,
                    path: path,
                    displayName: asset?.displayName ?? path.map {
                        URL(fileURLWithPath: $0).lastPathComponent
                    },
                    sceneIndex: match.sceneIndex,
                    startSeconds: match.start,
                    endSeconds: match.end,
                    score: match.score,
                    range: timeRange(
                        startSeconds: match.start,
                        endSeconds: match.end
                    )
                )
            )
            if results.count == topK {
                break
            }
        }
        return results
    }
}
