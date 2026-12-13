import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Relinks a missing asset without changing any clip. Durations and media
    /// kind are refreshed, then preview and save use the new file.
    public func relinkAsset(_ assetID: AssetID, to url: URL) async {
        do {
            let isImage = StillAssetSupport.isImage(url)
            let duration: RationalTime
            if isImage {
                duration = (try? RationalTime(num: 6, den: 1)) ?? .zero
            } else {
                duration = try await Self.duration(of: url)
            }
            assetURLs[assetID] = url
            assetDurations[assetID] = duration
            assetKinds[assetID] = isImage ? .image : .video
            missingAssetRefs.removeAll { $0.id == assetID }
            isImportedTimeline = true
            syncTimelineDuration()
            rebuildPreview()
            succeed("已重新链接 \(url.lastPathComponent)。")
        } catch {
            fail("重新链接失败：\(error.localizedDescription)")
        }
    }
}
