import AVFoundation
import TimelineCore

extension AVCompositionBuilder {
    func insertTransitions(
        for track: VideoTrackBuild,
        trackIndex: Int,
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
            let overlayTrack: CMPersistentTrackID?
            if current.segment.sourceKind == .video {
                overlayTrack = try await insertOverlay(
                    current: current,
                    duration: duration,
                    into: composition,
                    assets: assets
                )
                guard overlayTrack != nil else { continue }
            } else {
                overlayTrack = nil
            }
            transitions.append(
                makeTransition(
                    TransitionPair(
                        current: current,
                        next: next,
                        track: track,
                        trackIndex: trackIndex
                    ),
                    transition: transition,
                    duration: duration,
                    overlayTrack: overlayTrack
                )
            )
        }
        return transitions
    }

    private struct TransitionPair {
        let current: VideoSegmentBuild
        let next: VideoSegmentBuild
        let track: VideoTrackBuild
        let trackIndex: Int
    }

    private func makeTransition(
        _ pair: TransitionPair,
        transition: Transition,
        duration: RationalTime,
        overlayTrack: CMPersistentTrackID?
    ) -> TransitionBuild {
        TransitionBuild(
            fromTrackID: overlayTrack,
            fromSegment: pair.current.segment,
            fromPreferredTransform: pair.current.preferredTransform,
            toTrackID: pair.next.segment.sourceKind == .video
                ? pair.track.trackID
                : nil,
            toSegment: pair.next.segment,
            toPreferredTransform: pair.next.preferredTransform,
            fromTrackIndex: pair.trackIndex,
            toTrackIndex: pair.trackIndex,
            kind: transition.kind,
            start: pair.current.segment.destRange.end,
            duration: duration
        )
    }

    func transitionDuration(
        current: VideoSegmentBuild,
        next: VideoSegmentBuild,
        transition: Transition,
        assets: [AssetID: URL]
    ) async throws -> RationalTime? {
        if current.segment.sourceKind != .video {
            let resolved = min(
                transition.duration,
                current.segment.destRange.duration,
                next.segment.destRange.duration
            )
            return resolved > .zero ? resolved : nil
        }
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
            let sourceHandle = try? duration - current.segment.sourceRange.end,
            sourceHandle > .zero,
            let handle = try? current.segment.speed.destinationDuration(
                forSource: sourceHandle
            ),
            handle > .zero
        else {
            return nil
        }
        // The transition lives on the timeline, so its bounds are destination
        // time; the source handle is converted through the clip's rate first.
        let resolved = min(
            transition.duration,
            handle,
            next.segment.destRange.duration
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
        let sourceDuration = try current.segment.speed.sourceDuration(
            forDestination: duration
        )
        let sourceRange = try TimeRange(
            start: current.segment.sourceRange.end,
            end: current.segment.sourceRange.end + sourceDuration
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
        let start = MediaTime.cmTime(current.segment.destRange.end)
        try withExtendedLifetime(source.asset) {
            try overlayTrack.insertTimeRange(
                MediaTime.cmTimeRange(sourceRange),
                of: videoSource,
                at: start
            )
        }
        if sourceDuration != duration {
            overlayTrack.scaleTimeRange(
                CMTimeRange(
                    start: start,
                    duration: MediaTime.cmTime(sourceDuration)
                ),
                toDuration: MediaTime.cmTime(duration)
            )
        }
        return overlayTrack.trackID
    }

}
