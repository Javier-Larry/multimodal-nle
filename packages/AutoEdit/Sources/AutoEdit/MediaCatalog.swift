import AVFoundation
import Foundation
import TimelineCore

public enum MediaCatalogError: Error, Equatable, Sendable {
    case unreadable(URL)
    case invalidDuration(URL)
    case duplicateAsset(AssetID)
}

/// One media file the planner may use, with its measured duration.
///
/// Durations come from AVFoundation once and are stored as `RationalTime`, so
/// candidate generation never rounds against floating-point seconds.
public struct MediaAsset: Codable, Hashable, Sendable {
    public let id: AssetID
    public let url: URL
    public let duration: RationalTime
    public let displayName: String

    public init(
        id: AssetID = AssetID(),
        url: URL,
        duration: RationalTime,
        displayName: String? = nil
    ) {
        self.id = id
        self.url = url
        self.duration = duration
        self.displayName = displayName ?? url.lastPathComponent
    }
}

public struct MediaCatalog: Codable, Hashable, Sendable {
    public let assets: [MediaAsset]

    public init(assets: [MediaAsset]) throws(MediaCatalogError) {
        var seen = Set<AssetID>()
        for asset in assets {
            guard seen.insert(asset.id).inserted else {
                throw .duplicateAsset(asset.id)
            }
            guard asset.duration > .zero else {
                throw .invalidDuration(asset.url)
            }
        }
        self.assets = assets
    }

    public func asset(_ id: AssetID) -> MediaAsset? {
        assets.first { $0.id == id }
    }

    public var urls: [AssetID: URL] {
        Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0.url) })
    }

    public var durations: [AssetID: RationalTime] {
        Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0.duration) })
    }

    public static func load(urls: [URL]) async throws -> MediaCatalog {
        var assets: [MediaAsset] = []
        for url in urls {
            let avAsset = AVURLAsset(url: url)
            let duration: CMTime
            do {
                duration = try await avAsset.load(.duration)
            } catch {
                throw MediaCatalogError.unreadable(url)
            }
            let seconds = CMTimeGetSeconds(duration)
            guard seconds.isFinite, seconds > 0 else {
                throw MediaCatalogError.invalidDuration(url)
            }
            let scaled = Int64((seconds * 600).rounded())
            guard scaled > 0,
                  let time = try? RationalTime(num: scaled, den: 600) else {
                throw MediaCatalogError.invalidDuration(url)
            }
            assets.append(MediaAsset(url: url, duration: time))
        }
        return try MediaCatalog(assets: assets)
    }
}
