import EditTools
import Foundation
import TimelineCore

extension TemplatePlanner {
    func visualAssets(
        catalog: MediaCatalog,
        talkID: AssetID?,
        musicID: AssetID?
    ) -> [MediaAsset] {
        catalog.assets.filter {
            $0.id != talkID && $0.id != musicID
                && ($0.kind == .video || $0.kind == .image)
        }
    }

    func motion(for asset: MediaAsset, index: Int) -> MotionRecipe {
        if asset.kind == .image {
            return .kenBurns
        }
        return index % 2 == 0 ? .pushIn : .panLeft
    }

    func fillScale(for asset: MediaAsset) -> Double {
        guard asset.kind == .image,
              let size = asset.pixelSize,
              size.width > 0,
              size.height > 0 else {
            return 1
        }
        let imageAspect = size.width / size.height
        let renderAspect = 16.0 / 9.0
        return imageAspect > renderAspect
            ? imageAspect / renderAspect
            : renderAspect / imageAspect
    }

    func sourceRange(
        asset: MediaAsset,
        duration: Double
    ) -> TimeRange? {
        if asset.kind == .image {
            return range(start: 0, duration: duration)
        }
        let available = EditTime.seconds(asset.duration)
        return range(start: 0, duration: min(duration, available))
    }

    func range(start: Double, duration: Double) -> TimeRange? {
        guard duration > 0.01,
              let startTime = EditTime.time(seconds: start),
              let durationTime = EditTime.time(seconds: duration) else {
            return nil
        }
        do {
            let end = try startTime + durationTime
            return try TimeRange(start: startTime, end: end)
        } catch {
            return nil
        }
    }
}
