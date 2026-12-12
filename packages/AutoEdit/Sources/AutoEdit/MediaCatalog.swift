import AVFoundation
import CoreGraphics
import EditTools
import Foundation
import ImageIO
import TimelineCore

public enum MediaCatalogError: Error, Equatable, Sendable {
    case unreadable(URL)
    case invalidDuration(URL)
    case duplicateAsset(AssetID)
}

public enum MediaAssetKind: String, Codable, Hashable, Sendable {
    case video
    case image
    case audio
}

/// One media file the planner may use, with its measured duration.
///
/// Durations come from AVFoundation once and are stored as `RationalTime`, so
/// candidate generation never rounds against floating-point seconds. Images
/// get a nominal duration (they can be shown for any length) and their pixel
/// size, which the template compiler uses to fill the frame without bars.
public struct MediaAsset: Codable, Hashable, Sendable {
    public let id: AssetID
    public let url: URL
    public let duration: RationalTime
    public let displayName: String
    public let kind: MediaAssetKind
    public let pixelSize: CGSize?

    public init(
        id: AssetID = AssetID(),
        url: URL,
        duration: RationalTime,
        displayName: String? = nil,
        kind: MediaAssetKind = .video,
        pixelSize: CGSize? = nil
    ) {
        self.id = id
        self.url = url
        self.duration = duration
        self.displayName = displayName ?? url.lastPathComponent
        self.kind = kind
        self.pixelSize = pixelSize
    }

    public static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp", "bmp"
    ]

    public static func isImageURL(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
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
            if MediaAsset.isImageURL(url) {
                guard let duration = EditTime.time(seconds: 30) else {
                    throw MediaCatalogError.invalidDuration(url)
                }
                assets.append(
                    MediaAsset(
                        url: url,
                        duration: duration,
                        kind: .image,
                        pixelSize: imagePixelSize(url)
                    )
                )
                continue
            }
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

    private static func imagePixelSize(_ url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source,
                  0,
                  nil
              ) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.doubleValue > 0,
              height.doubleValue > 0 else {
            return nil
        }
        return CGSize(
            width: width.doubleValue,
            height: height.doubleValue
        )
    }
}
