import AVFoundation
import TimelineCore

/// Builds an `AVMutableComposition` from a `CompositionPlan` plus resolved
/// asset URLs.
///
/// All timeline math stays in `CompositionPlan`; this type only talks to
/// AVFoundation. Video is already flattened to one topmost-wins track; audio
/// keeps one composition track per timeline track so AVFoundation can mix them.
///
/// The source `AVURLAsset` must stay alive while its tracks are inserted:
/// tracks do not retain their asset strongly, and a deallocated asset makes
/// `insertTimeRange` fail with an opaque -12780.
@MainActor
public final class AVCompositionBuilder {
    public init() {}

    public func makePlayerItem(
        plan: CompositionPlan,
        assets: [AssetID: URL]
    ) async throws -> AVPlayerItem {
        let composition = try await makeComposition(plan: plan, assets: assets)
        let item = AVPlayerItem(asset: composition)
        let audioTracks = composition.tracks(withMediaType: .audio)
        if audioTracks.count > 1 {
            item.audioMix = Self.unityAudioMix(tracks: audioTracks)
        }
        return item
    }

    /// AVPlayer otherwise tends to pick one audio track; an explicit mix keeps
    /// music, voice-over, and embedded video audio together.
    static func unityAudioMix(
        tracks: [AVAssetTrack]
    ) -> AVAudioMix {
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.map { track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.setVolume(1, at: .zero)
            return parameters
        }
        return mix
    }

    /// Builds the shared composition used by preview and export.
    public func makeComposition(
        plan: CompositionPlan,
        assets: [AssetID: URL]
    ) async throws -> AVMutableComposition {
        guard !plan.videoSegments.isEmpty || !plan.allAudioTracks.isEmpty else {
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
        for segments in plan.allAudioTracks where !segments.isEmpty {
            await insertAudio(segments, into: composition, assets: assets)
        }

        return composition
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
            let source = try await loadSources(for: segment.assetID, assets: assets)
            guard let videoSource = source.video.first else {
                throw RenderPipelineError.noVideoTrack(segment.assetID)
            }

            try withExtendedLifetime(source.asset) {
                try videoTrack.insertTimeRange(
                    MediaTime.cmTimeRange(segment.sourceRange),
                    of: videoSource,
                    at: MediaTime.cmTime(segment.destRange.start)
                )
            }
            if index == 0 {
                // Preserve rotation metadata of the first source. Mixed
                // orientations need the export video composition, and the
                // Metal compositor later.
                videoTrack.preferredTransform = try await videoSource.load(.preferredTransform)
            }
        }
    }

    /// Missing or short audio is skipped: silence is better than failing the
    /// whole preview or export. The composition track is created lazily so a
    /// silent source never leaves an empty audio track behind; AVFoundation
    /// rejects those during export.
    private func insertAudio(
        _ segments: [CompositionSegment],
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async {
        var audioTrack: AVMutableCompositionTrack?

        for segment in segments {
            guard
                let source = try? await loadSources(for: segment.assetID, assets: assets),
                let audioSource = source.audio.first
            else {
                continue
            }
            if audioTrack == nil {
                audioTrack = composition.addMutableTrack(
                    withMediaType: .audio,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                )
            }
            guard let audioTrack else { return }
            withExtendedLifetime(source.asset) {
                try? audioTrack.insertTimeRange(
                    MediaTime.cmTimeRange(segment.sourceRange),
                    of: audioSource,
                    at: MediaTime.cmTime(segment.destRange.start)
                )
            }
        }
    }

    private func loadSources(
        for assetID: AssetID,
        assets: [AssetID: URL]
    ) async throws -> LoadedSource {
        guard let url = assets[assetID] else {
            throw RenderPipelineError.assetMissing(assetID)
        }
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        return LoadedSource(asset: asset, video: video, audio: audio)
    }
}

private struct LoadedSource {
    let asset: AVURLAsset
    let video: [AVAssetTrack]
    let audio: [AVAssetTrack]
}
