import AVFoundation
import TimelineCore

extension AVCompositionBuilder {
    func insertTransitions(
        for track: VideoTrackBuild,
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async throws -> [TransitionBuild] {
        guard track.segments.count > 1 else {
            return []
        }
        var transitions: [TransitionBuild] = []
        for index in 0..<(track.segments.count - 1) {
            let current = track.segments[index]
            let next = track.segments[index + 1]
            guard let transition = current.segment.transitionOut else {
                continue
            }
            guard
                let duration = try await transitionDuration(
                    current: current,
                    next: next,
                    transition: transition,
                    assets: assets
                )
            else {
                continue
            }
            guard
                let overlayTrack = try await insertOverlay(
                    current: current,
                    duration: duration,
                    into: composition,
                    assets: assets
                )
            else {
                continue
            }
            transitions.append(
                TransitionBuild(
                    trackID: overlayTrack,
                    fromPreferredTransform: current.preferredTransform,
                    toTrackID: track.trackID,
                    toPreferredTransform: next.preferredTransform,
                    kind: transition.kind,
                    start: current.segment.destRange.end,
                    duration: duration
                )
            )
        }
        return transitions
    }

    func transitionDuration(
        current: VideoSegmentBuild,
        next: VideoSegmentBuild,
        transition: Transition,
        assets: [AssetID: URL]
    ) async throws -> RationalTime? {
        let source = try await loadSources(
            for: current.segment.assetID,
            assets: assets
        )
        guard source.video.first != nil else {
            throw RenderPipelineError.noVideoTrack(current.segment.assetID)
        }
        let assetDuration = try await source.asset.load(.duration)
        guard
            let duration = MediaTime.rationalTime(assetDuration),
            let handle = try? duration - current.segment.sourceRange.end,
            handle > .zero
        else {
            return nil
        }
        let resolved = min(
            transition.duration,
            handle,
            next.segment.sourceRange.duration
        )
        return resolved > .zero ? resolved : nil
    }

    func insertOverlay(
        current: VideoSegmentBuild,
        duration: RationalTime,
        into composition: AVMutableComposition,
        assets: [AssetID: URL]
    ) async throws -> CMPersistentTrackID? {
        let source = try await loadSources(
            for: current.segment.assetID,
            assets: assets
        )
        guard let videoSource = source.video.first else {
            throw RenderPipelineError.noVideoTrack(current.segment.assetID)
        }
        let sourceRange = try TimeRange(
            start: current.segment.sourceRange.end,
            end: current.segment.sourceRange.end + duration
        )
        guard
            let overlayTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
        else {
            throw RenderPipelineError.compositionTrackUnavailable
        }
        overlayTrack.preferredTransform = .identity
        try withExtendedLifetime(source.asset) {
            try overlayTrack.insertTimeRange(
                MediaTime.cmTimeRange(sourceRange),
                of: videoSource,
                at: MediaTime.cmTime(current.segment.destRange.end)
            )
        }
        return overlayTrack.trackID
    }

}
