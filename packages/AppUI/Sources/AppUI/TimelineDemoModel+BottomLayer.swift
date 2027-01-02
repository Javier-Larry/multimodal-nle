import AutoEdit
import TimelineCore

extension TimelineDemoModel {
    /// Imported media as semantic-library assets. The project does not persist
    /// measured asset durations, so the maximum source extent used by any clip
    /// is the best local duration available for indexing and XML export.
    func bottomLayerAssets() -> [MediaAsset] {
        assetURLs.map { id, url in
            let extensionName = url.pathExtension.lowercased()
            let kind: MediaAssetKind
            if MediaAsset.isImageURL(url) {
                kind = .image
            } else if ["wav", "mp3", "m4a", "aac", "aif", "aiff", "flac", "caf"].contains(extensionName) {
                kind = .audio
            } else {
                kind = .video
            }
            let durations = bottomLayerDurations()
            return MediaAsset(
                id: id,
                url: url,
                duration: durations[id] ?? .zero,
                displayName: url.lastPathComponent,
                kind: kind
            )
        }
        .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    func bottomLayerDurations() -> [AssetID: RationalTime] {
        var result: [AssetID: RationalTime] = [:]
        for sequence in project.sequences {
            for track in sequence.tracks {
                for clip in track.clips {
                    let end = clip.sourceRange.end
                    if let existing = result[clip.assetID], existing >= end { continue }
                    result[clip.assetID] = end
                }
            }
        }
        return result
    }
}
