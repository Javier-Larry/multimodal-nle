import AVFoundation
import CoreGraphics
import TimelineCore

/// A built composition plus the video layers the Metal compositor must draw.
struct CompositionBuild {
    let composition: AVMutableComposition
    let videoTracks: [VideoTrackBuild]
    let transitions: [TransitionBuild]
    let audioTracks: [AudioTrackBuild]
    /// Parsed LUT tables keyed by the path stored on the clip. Loading happens
    /// once per build so the render callback never touches the filesystem.
    let luts: [String: LUTTable]
    /// Still images loaded once per build; alpha is preserved.
    let images: [AssetID: CGImage]
    /// Frames for compositor instructions that have no video source.
    let baseTrackID: CMPersistentTrackID?
}

struct VideoTrackBuild {
    let trackID: CMPersistentTrackID?
    let segments: [VideoSegmentBuild]
}

struct AudioTrackBuild {
    let trackID: CMPersistentTrackID
    let segments: [CompositionSegment]
}

struct VideoSegmentBuild {
    let segment: CompositionSegment
    let preferredTransform: CGAffineTransform
}

struct TransitionBuild {
    let fromTrackID: CMPersistentTrackID?
    let fromSegment: CompositionSegment
    let fromPreferredTransform: CGAffineTransform
    let toTrackID: CMPersistentTrackID?
    let toSegment: CompositionSegment
    let toPreferredTransform: CGAffineTransform
    let fromTrackIndex: Int
    let toTrackIndex: Int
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

        if let audioMix = Self.makeAudioMix(build: build) {
            item.audioMix = audioMix
        }
        if plan.allAudioTracks.joined().contains(where: { !$0.speed.isNormal }) {
            item.audioTimePitchAlgorithm = .spectral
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
        for (index, segments) in plan.videoTracks.enumerated() where !segments.isEmpty {
            let build = try await insertVideo(
                segments,
                into: composition,
                assets: assets
            )
            videoTracks.append(build)
            transitions += try await insertTransitions(
                for: build,
                trackIndex: index,
                into: composition,
                assets: assets
            )
        }
        var audioTracks: [AudioTrackBuild] = []
        for segments in plan.allAudioTracks where !segments.isEmpty {
            if let build = await insertAudio(segments, into: composition, assets: assets) {
                audioTracks.append(build)
            }
        }

        let baseTrackID = try await insertBaseTrack(
            into: composition,
            duration: plan.duration
        )
        return CompositionBuild(
            composition: composition,
            videoTracks: videoTracks,
            transitions: transitions,
            audioTracks: audioTracks,
            luts: try loadLUTs(for: plan),
            images: try loadImages(for: plan, assets: assets),
            baseTrackID: baseTrackID
        )
    }

    private func loadLUTs(for plan: CompositionPlan) throws -> [String: LUTTable] {
        var tables: [String: LUTTable] = [:]
        for segments in plan.videoTracks {
            for segment in segments {
                guard
                    let reference = segment.lut,
                    tables[reference.path] == nil
                else {
                    continue
                }
                do {
                    tables[reference.path] = try LUTLoader.load(
                        path: reference.path,
                        expectedGridSize: reference.gridSize
                    )
                } catch let error as LUTError {
                    throw RenderPipelineError.lutInvalid(
                        path: reference.path,
                        reason: error.description
                    )
                }
            }
        }
        return tables
    }

    private func insertVideo(
        _ segments: [CompositionSegment],
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async throws -> VideoTrackBuild {
        var videoTrack: AVMutableCompositionTrack?
        var builtSegments: [VideoSegmentBuild] = []
        builtSegments.reserveCapacity(segments.count)
        for segment in segments where segment.sourceKind == .video {
            if videoTrack == nil {
                guard
                    let track = composition.addMutableTrack(
                        withMediaType: .video,
                        preferredTrackID: kCMPersistentTrackID_Invalid
                    )
                else {
                    throw RenderPipelineError.compositionTrackUnavailable
                }
                track.preferredTransform = .identity
                videoTrack = track
            }
            guard let videoTrack else {
                throw RenderPipelineError.compositionTrackUnavailable
            }
            builtSegments.append(
                try await appendVideoSegment(
                    segment,
                    to: videoTrack,
                    assets: assets
                )
            )
        }
        for segment in segments where segment.sourceKind != .video {
            builtSegments.append(
                VideoSegmentBuild(
                    segment: segment,
                    preferredTransform: .identity
                )
            )
        }
        builtSegments.sort { $0.segment.destRange.start < $1.segment.destRange.start }
        return VideoTrackBuild(trackID: videoTrack?.trackID, segments: builtSegments)
    }

    private func appendVideoSegment(
        _ segment: CompositionSegment,
        to videoTrack: AVMutableCompositionTrack,
        assets: [AssetID: URL]
    ) async throws -> VideoSegmentBuild {
        let source = try await loadSources(for: segment.assetID, assets: assets)
        guard let videoSource = source.video.first else {
            throw RenderPipelineError.noVideoTrack(segment.assetID)
        }
        let start = MediaTime.cmTime(segment.destRange.start)
        try withExtendedLifetime(source.asset) {
            try videoTrack.insertTimeRange(
                MediaTime.cmTimeRange(segment.sourceRange),
                of: videoSource,
                at: start
            )
        }
        scale(
            track: videoTrack,
            at: segment.destRange.start,
            from: segment.sourceRange.duration,
            to: segment.destRange.duration
        )
        let preferredTransform = try await videoSource.load(.preferredTransform)
        return VideoSegmentBuild(
            segment: segment,
            preferredTransform: preferredTransform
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
    ) async -> AudioTrackBuild? {
        var audioTrack: AVMutableCompositionTrack?
        var inserted: [CompositionSegment] = []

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
            guard let audioTrack else { return nil }
            let start = MediaTime.cmTime(segment.destRange.start)
            let insertedRange = MediaTime.cmTimeRange(segment.sourceRange)
            var didInsert = false
            withExtendedLifetime(source.asset) {
                do {
                    try audioTrack.insertTimeRange(
                        insertedRange,
                        of: audioSource,
                        at: start
                    )
                    didInsert = true
                } catch {
                    didInsert = false
                }
            }
            guard didInsert else {
                continue
            }
            scale(
                track: audioTrack,
                at: segment.destRange.start,
                from: segment.sourceRange.duration,
                to: segment.destRange.duration
            )
            inserted.append(segment)
        }

        guard let audioTrack, !inserted.isEmpty else {
            return nil
        }
        return AudioTrackBuild(trackID: audioTrack.trackID, segments: inserted)
    }

    private func scale(
        track: AVMutableCompositionTrack,
        at start: RationalTime,
        from sourceDuration: RationalTime,
        to destinationDuration: RationalTime
    ) {
        guard sourceDuration != destinationDuration else {
            return
        }
        track.scaleTimeRange(
            CMTimeRange(
                start: MediaTime.cmTime(start),
                duration: MediaTime.cmTime(sourceDuration)
            ),
            toDuration: MediaTime.cmTime(destinationDuration)
        )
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
