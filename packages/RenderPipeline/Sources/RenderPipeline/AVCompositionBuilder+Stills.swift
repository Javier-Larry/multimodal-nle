import AVFoundation
import CoreGraphics
import TimelineCore

extension AVCompositionBuilder {
    func insertBaseTrack(
        into composition: AVMutableComposition,
        duration: RationalTime
    ) async throws -> CMPersistentTrackID? {
        guard duration > .zero else { return nil }
        let url = try await BlackVideoFactory.videoURL()
        let asset = AVURLAsset(url: url)
        guard
            let source = try await asset.loadTracks(withMediaType: .video).first,
            let track = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        track.preferredTransform = .identity
        let assetDuration = try await asset.load(.duration)
        guard let oneSecond = MediaTime.rationalTime(assetDuration) else {
            throw RenderPipelineError.invalidRenderSettings
        }
        var cursor = RationalTime.zero
        while cursor < duration {
            let remaining = try duration - cursor
            let chunk = min(oneSecond, remaining)
            guard chunk > .zero else { break }
            try withExtendedLifetime(asset) {
                try track.insertTimeRange(
                    MediaTime.cmTimeRange(
                        try TimeRange(start: .zero, end: chunk)
                    ),
                    of: source,
                    at: MediaTime.cmTime(cursor)
                )
            }
            cursor = try cursor + chunk
        }
        return track.trackID
    }

    func loadImages(
        for plan: CompositionPlan,
        assets: [AssetID: URL]
    ) throws -> [AssetID: CGImage] {
        var images: [AssetID: CGImage] = [:]
        for segments in plan.videoTracks {
            for segment in segments where segment.sourceKind == .image {
                guard images[segment.assetID] == nil else { continue }
                guard let url = assets[segment.assetID] else {
                    throw RenderPipelineError.assetMissing(segment.assetID)
                }
                images[segment.assetID] = try StillImageLoader.load(
                    url: url,
                    assetID: segment.assetID
                )
            }
        }
        return images
    }

}
