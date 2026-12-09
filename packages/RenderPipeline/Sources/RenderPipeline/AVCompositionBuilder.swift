import AVFoundation
import TimelineCore

/// Builds an `AVPlayerItem` from a `CompositionPlan` plus resolved asset URLs.
///
/// All timeline math stays in `CompositionPlan`; this type only talks to
/// AVFoundation. Video is already flattened to one topmost-wins track; audio
/// keeps one composition track per audible timeline track so AVFoundation can
/// mix them.
@MainActor
public final class AVCompositionBuilder {
    public init() {}

    public func makePlayerItem(
        plan: CompositionPlan,
        assets: [AssetID: URL]
    ) async throws -> AVPlayerItem {
        let hasAudio = plan.audioTracks.contains { !$0.isEmpty }
        guard !plan.videoSegments.isEmpty || hasAudio else {
            throw RenderPipelineError.emptyTimeline
        }

        let composition = AVMutableComposition()

        if !plan.videoSegments.isEmpty {
            try await insertVideo(
                plan.videoSegments,
                into: composition,
                assets: assets
            )
        }
        for segments in plan.audioTracks where !segments.isEmpty {
            try await insertAudio(segments, into: composition, assets: assets)
        }

        return AVPlayerItem(asset: composition)
    }

    private func insertVideo(
        _ segments: [CompositionSegment],
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async throws {
        guard
            let videoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }

        for (index, segment) in segments.enumerated() {
            let sources = try await loadSources(for: segment.assetID, assets: assets)
            guard let videoSource = sources.video.first else {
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
        }
    }

    private func insertAudio(
        _ segments: [CompositionSegment],
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async throws {
        guard
            let audioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }

        for segment in segments {
            let sources = try await loadSources(for: segment.assetID, assets: assets)
            guard let audioSource = sources.audio.first else {
                // Some assets have short or missing audio; silence is better
                // than failing the whole preview.
                continue
            }
            try? audioTrack.insertTimeRange(
                MediaTime.cmTimeRange(segment.sourceRange),
                of: audioSource,
                at: MediaTime.cmTime(segment.destRange.start)
            )
        }
    }

    private func loadSources(
        for assetID: AssetID,
        assets: [AssetID: URL]
    ) async throws -> (video: [AVAssetTrack], audio: [AVAssetTrack]) {
        guard let url = assets[assetID] else {
            throw RenderPipelineError.assetMissing(assetID)
        }
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        return (video, audio)
    }
}
