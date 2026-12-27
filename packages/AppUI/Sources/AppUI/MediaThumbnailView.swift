import AVFoundation
import SwiftUI

/// Async first-frame thumbnail for media pool cards and the color strip.
/// Only real decoded frames are shown; the placeholder is a dark glass well.
struct MediaThumbnailView: View {
    let url: URL
    var time: Double = 0.2

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            InstrumentColor.recess.color
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
        }
        .clipped()
        .task(id: url) {
            await load()
        }
    }

    private func load() async {
        if StillAssetSupport.isImage(url) {
            image = NSImage(contentsOf: url)
            return
        }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 180)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        guard
            let result = try? await generator.image(
                at: CMTime(seconds: time, preferredTimescale: 600)
            )
        else {
            return
        }
        image = NSImage(
            cgImage: result.image,
            size: NSSize(width: result.image.width, height: result.image.height)
        )
    }
}
