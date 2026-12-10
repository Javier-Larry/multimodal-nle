import AVFoundation
import TimelineCore

/// A built composition plus the video layers the Metal compositor must draw.
struct CompositionBuild {
    let composition: AVMutableComposition
    let videoTracks: [VideoTrackBuild]
    let transitions: [TransitionBuild]
}

struct VideoTrackBuild {
    let trackID: CMPersistentTrackID
    let segments: [VideoSegmentBuild]
}

struct VideoSegmentBuild {
    let segment: CompositionSegment
    let preferredTransform: CGAffineTransform
}

struct TransitionBuild {
    let trackID: CMPersistentTrackID
    let fromPreferredTransform: CGAffineTransform
    let toTrackID: CMPersistentTrackID
    let toPreferredTransform: CGAffineTransform
    let kind: TransitionKind
    let start: RationalTime
    let duration: RationalTime
}

/// Builds an `AVMutableComposition` from a `CompositionPlan` plus resolved
/// asset URLs.
///
/// Video keeps one composition track per timeline video track so the custom
/// compositor can stack them. Audio keeps one track per audible list.
///
/// The source `AVURLAsset` must stay alive while its tracks are inserted:
/// tracks do not retain their asset strongly, and a deallocated asset makes
/// `insertTimeRange` fail with an opaque `-12780`.
@MainActor
final class AVCompositionBuilder {
    init() {}

    func makePlayerItem(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: RenderSettings
    ) async throws -> AVPlayerItem {
        let build = try await makeBuild(plan: plan, assets: assets)
        let item = AVPlayerItem(asset: build.composition)
        if !build.videoTracks.isEmpty {
            item.videoComposition = RenderPlanBuilder.makeVideoComposition(
                build: build,
                plan: plan,
                settings: settings
            )
        }

        let audioTracks = build.composition.tracks(withMediaType: .audio)
        if audioTracks.count > 1 {
            item.audioMix = Self.unityAudioMix(tracks: audioTracks)
        }
        return item
    }

    func makeBuild(
        plan: CompositionPlan,
        assets: [AssetID: URL]
    ) async throws -> CompositionBuild {
        guard !plan.videoTracks.isEmpty || !plan.allAudioTracks.isEmpty else {
            throw RenderPipelineError.emptyTimeline
        }

        let composition = AVMutableComposition()
        var videoTracks: [VideoTrackBuild] = []
        var transitions: [TransitionBuild] = []
        for segments in plan.videoTracks where !segments.isEmpty {
            let build = try await insertVideo(
                segments,
                into: composition,
                assets: assets
            )
            videoTracks.append(build)
            transitions += try await insertTransitions(
                for: build,
                into: composition,
                assets: assets
            )
        }
        for segments in plan.allAudioTracks where !segments.isEmpty {
            await insertAudio(segments, into: composition, assets: assets)
        }

        return CompositionBuild(
            composition: composition,
            videoTracks: videoTracks,
            transitions: transitions
        )
    }

    private func insertVideo(
        _ segments: [CompositionSegment],
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async throws -> VideoTrackBuild {
        guard
            let videoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        // Orientation is applied by the Metal compositor from the source
        // track's preferred transform, not by the composition track.
        videoTrack.preferredTransform = .identity

        var builtSegments: [VideoSegmentBuild] = []
        builtSegments.reserveCapacity(segments.count)
        for segment in segments {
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
            let preferredTransform = try await videoSource.load(.preferredTransform)
            builtSegments.append(
                VideoSegmentBuild(
                    segment: segment,
                    preferredTransform: preferredTransform
                )
            )
        }

        return VideoTrackBuild(
            trackID: videoTrack.trackID,
            segments: builtSegments
        )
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

    func loadSources(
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

struct LoadedSource {
    let asset: AVURLAsset
    let video: [AVAssetTrack]
    let audio: [AVAssetTrack]
}
