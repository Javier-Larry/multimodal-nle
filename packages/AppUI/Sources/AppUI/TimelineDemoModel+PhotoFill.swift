import CoreGraphics
import Foundation
import ImageIO
import TimelineCore

extension TimelineDemoModel {
    func photoFillScale(for clip: Clip) -> Double? {
        guard clip.sourceKind == .image,
              let url = assetURLs[clip.assetID],
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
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
        let imageAspect = width.doubleValue / height.doubleValue
        let renderAspect = 16.0 / 9.0
        return imageAspect > renderAspect
            ? imageAspect / renderAspect
            : renderAspect / imageAspect
    }

    public func setSelectedClipPhotoFill(_ fill: Bool) {
        guard let clip = selectedClip, clip.sourceKind == .image else { return }
        var transform = clip.transform
        transform.scale = fill ? (photoFillScale(for: clip) ?? 1) : 1
        setSelectedClipTransform(transform)
    }

    public var selectedPhotoIsFilled: Bool {
        guard let clip = selectedClip, clip.sourceKind == .image else {
            return true
        }
        return clip.transform.scale > 1.01
    }
}
