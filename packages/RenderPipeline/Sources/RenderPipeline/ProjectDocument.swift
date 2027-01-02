import Foundation
import TimelineCore

/// Failures while loading or saving a project document.
public enum ProjectDocumentError: Error, Equatable, Sendable {
    case unsupportedFormatVersion(Int)
    case unreadable(URL)
    case unwritable(URL)
    case invalidDocument
}

/// A resolvable media reference stored next to the timeline.
///
/// The path is a human-readable fallback. The bookmark is what survives the
/// file being moved by the user or the app running inside a sandbox.
public struct AssetReference: Codable, Hashable, Sendable {
    public let id: AssetID
    public let displayName: String
    public let path: String
    public let bookmark: Data?
    public let duration: RationalTime?

    public init(
        id: AssetID,
        displayName: String,
        path: String,
        bookmark: Data?,
        duration: RationalTime? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.path = path
        self.bookmark = bookmark
        self.duration = duration
    }

    public init(id: AssetID, url: URL, duration: RationalTime? = nil) {
        self.init(
            id: id,
            displayName: url.lastPathComponent,
            path: url.path,
            bookmark: Self.makeBookmark(for: url),
            duration: duration
        )
    }

    /// Resolves the bookmark first, then falls back to the stored path. The
    /// caller still decides whether a missing file should be relinked.
    public func resolveURL() -> URL? {
        if let bookmark {
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                return url
            }
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                return url
            }
        }
        return URL(fileURLWithPath: path)
    }

    public var isReachable: Bool {
        guard let url = resolveURL() else { return false }
        let didStart = url.startAccessingSecurityScopedResource()
        defer {
            if didStart {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return (try? url.checkResourceIsReachable()) ?? false
    }

    private static func makeBookmark(for url: URL) -> Data? {
        do {
            return try url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            return try? url.bookmarkData(
                options: [.minimalBookmark],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
    }
}

/// The file format written by `ProjectDocumentStore`.
///
/// Timeline JSON stays in L1 (`Project`); this wrapper only adds media
/// references and document metadata so a project can be reopened later.
public struct ProjectDocument: Codable, Hashable, Sendable {
    public static let currentFormatVersion = 1
    public static let fileExtension = "mnle"

    public let formatVersion: Int
    public var project: Project
    public var assets: [AssetReference]
    public var modifiedAt: Date
    /// Optional delivery dimensions chosen for this project. Older documents
    /// omit them and keep the platform preset's resolution.
    public var renderWidth: Int?
    public var renderHeight: Int?

    public init(
        project: Project,
        assets: [AssetReference],
        modifiedAt: Date = .now,
        renderWidth: Int? = nil,
        renderHeight: Int? = nil
    ) {
        var seen = Set<AssetID>()
        self.formatVersion = Self.currentFormatVersion
        self.project = project
        self.assets = assets.filter { seen.insert($0.id).inserted }
        self.modifiedAt = modifiedAt
        self.renderWidth = renderWidth
        self.renderHeight = renderHeight
    }

    /// Builds references from the in-memory asset table used by preview/export.
    public init(
        project: Project,
        assetURLs: [AssetID: URL],
        durations: [AssetID: RationalTime] = [:],
        modifiedAt: Date = .now,
        renderWidth: Int? = nil,
        renderHeight: Int? = nil
    ) {
        let assets = assetURLs
            .map { id, url in
                AssetReference(id: id, url: url, duration: durations[id])
            }
            .sorted {
                if $0.displayName != $1.displayName {
                    return $0.displayName < $1.displayName
                }
                return $0.id.description < $1.id.description
            }
        self.init(
            project: project,
            assets: assets,
            modifiedAt: modifiedAt,
            renderWidth: renderWidth,
            renderHeight: renderHeight
        )
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion
        case project
        case assets
        case modifiedAt
        case renderWidth
        case renderHeight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        guard formatVersion == Self.currentFormatVersion else {
            throw ProjectDocumentError.unsupportedFormatVersion(formatVersion)
        }
        let project = try container.decode(Project.self, forKey: .project)
        let assets = try container.decode([AssetReference].self, forKey: .assets)
        let modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
        let renderWidth = try container.decodeIfPresent(Int.self, forKey: .renderWidth)
        let renderHeight = try container.decodeIfPresent(Int.self, forKey: .renderHeight)

        var seen = Set<AssetID>()
        for asset in assets where !seen.insert(asset.id).inserted {
            throw ProjectDocumentError.invalidDocument
        }
        self.init(
            project: project,
            assets: assets,
            modifiedAt: modifiedAt,
            renderWidth: renderWidth,
            renderHeight: renderHeight
        )
    }
}

/// A loaded document plus the media URLs that could still be resolved.
public struct LoadedProjectDocument: Sendable {
    public let document: ProjectDocument
    public let assets: [AssetID: URL]
    public let missingAssets: [AssetID]
}

/// Reads and writes `.mnle` files atomically.
public enum ProjectDocumentStore {
    public static func save(_ document: ProjectDocument, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(document)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
        } catch {
            throw ProjectDocumentError.unwritable(url)
        }
    }

    public static func load(from url: URL) throws -> LoadedProjectDocument {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ProjectDocumentError.unreadable(url)
        }

        let document: ProjectDocument
        do {
            document = try JSONDecoder().decode(ProjectDocument.self, from: data)
        } catch let error as ProjectDocumentError {
            throw error
        } catch {
            throw ProjectDocumentError.invalidDocument
        }

        var assets: [AssetID: URL] = [:]
        var missing: [AssetID] = []
        for asset in document.assets {
            guard let resolved = asset.resolveURL(), asset.isReachable else {
                missing.append(asset.id)
                continue
            }
            assets[asset.id] = resolved
        }
        return LoadedProjectDocument(
            document: document,
            assets: assets,
            missingAssets: missing
        )
    }
}
