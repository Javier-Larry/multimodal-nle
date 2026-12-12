import Foundation
import UniformTypeIdentifiers

enum StillAssetSupport {
    static func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else {
            return false
        }
        return type.conforms(to: .image)
    }

    static func isMovie(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else {
            return false
        }
        return type.conforms(to: .movie)
    }

    static let imageOpenTypes: [UTType] = [
        .image,
        .png,
        .jpeg,
        .heic,
        .tiff,
        .gif
    ]
}
