import AVFoundation
import TimelineCore

/// Builds an `AVPlayerItem` from a `CompositionPlan` plus resolved asset URLs.
///
/// All timeline math stays in `CompositionPlan`; this type only talks to
/// AVFoundation. It is main-actor bound because AVFoundation objects are not
/// Sendable and insertion work is short for v0.
@MainActor
public final class AVCompositionBuilder {
    public init() {}

    public func makePlayerItem(
        plan: CompositionPlan,
        assets: [AssetID: URL]
    ) async throws -> AVPlayerItem {
        guard !plan.segments.isEmpty else {
            throw RenderPipelineError.emptyTimeline
        }

        let composition = AVMutableComposition()
        guard
            let videoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        var audioTrack: AVMutableCompositionTrack?

        for (index, segment) in plan.segments.enumerated() {
            guard let url = assets[segment.assetID] else {
                throw RenderPipelineError.assetMissing(segment.assetID)
            }
            let asset = AVURLAsset(url: url)
            let videoSources = try await asset.loadTracks(withMediaType: .video)
            guard let videoSource = videoSources.first else {
                throw RenderPipelineError.noVideoTrack(segment.assetID)
            }

            try videoTrack.insertTimeRange(
                MediaTime.cmTimeRange(segment.sourceRange),
                of: videoSource,
                at: MediaTime.cmTime(segment.destRange.start)
            )
            if index == 0 {
                // Preserve rotation metadata of the first source. Mixed
                // orientations need a real video composition, which is v1.
                videoTrack.preferredTransform = try await videoSource.load(.preferredTransform)
            }

            let audioSources = try await asset.loadTracks(withMediaType: .audio)
            if let audioSource = audioSources.first {
                if audioTrack == nil {
                    audioTrack = composition.addMutableTrack(
                        withMediaType: .audio,
                        preferredTrackID: kCMPersistentTrackID_Invalid
                    )
                }
                // Some assets have short or missing audio; silence is better
                // than failing the whole preview.
                try? audioTrack?.insertTimeRange(
                    MediaTime.cmTimeRange(segment.sourceRange),
                    of: audioSource,
                    at: MediaTime.cmTime(segment.destRange.start)
                )
            }
        }

        return AVPlayerItem(asset: composition)
    }
}
