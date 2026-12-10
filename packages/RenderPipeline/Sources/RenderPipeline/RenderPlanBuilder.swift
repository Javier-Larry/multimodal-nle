import AVFoundation
import CoreMedia
import Foundation
import TimelineCore

/// Turns a layered composition build into one instruction per interval.
enum RenderPlanBuilder {
    static func makeVideoComposition(
        build: CompositionBuild,
        plan: CompositionPlan,
        settings: RenderSettings
    ) -> AVMutableVideoComposition {
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = CGSize(
            width: settings.width,
            height: settings.height
        )
        videoComposition.frameDuration = MediaTime.cmTime(settings.frameDuration)
        videoComposition.customVideoCompositorClass = MetalVideoCompositor.self
        videoComposition.instructions = makeInstructions(
            build: build,
            duration: plan.duration
        )
        return videoComposition
    }

    static func makeInstructions(
        build: CompositionBuild,
        duration: RationalTime
    ) -> [AVVideoCompositionInstructionProtocol] {
        let boundaries = boundaries(build: build, duration: duration)
        return (0..<(boundaries.count - 1)).compactMap { index in
            makeInstruction(
                build: build,
                start: boundaries[index],
                end: boundaries[index + 1]
            )
        }
    }

    private static func boundaries(
        build: CompositionBuild,
        duration: RationalTime
    ) -> [RationalTime] {
        var boundarySet = Set<RationalTime>([.zero, duration])
        for track in build.videoTracks {
            for built in track.segments {
                boundarySet.insert(built.segment.destRange.start)
                boundarySet.insert(built.segment.destRange.end)
            }
        }
        for transition in build.transitions {
            boundarySet.insert(transition.start)
            if let end = try? transition.start + transition.duration {
                boundarySet.insert(end)
            }
        }
        return boundarySet.sorted()
    }

    private static func makeInstruction(
        build: CompositionBuild,
        start: RationalTime,
        end: RationalTime
    ) -> MetalCompositionInstruction? {
        guard start < end, let interval = try? end - start else {
            return nil
        }
        let transition = build.transitions.first { transition in
            guard let transitionEnd = try? transition.start + transition.duration else {
                return false
            }
            return transition.start <= start && end <= transitionEnd
        }
        return MetalCompositionInstruction(
            timeRange: CMTimeRange(
                start: MediaTime.cmTime(start),
                duration: MediaTime.cmTime(interval)
            ),
            layers: makeLayers(
                build: build,
                start: start,
                end: end,
                activeTransition: transition
            )
        )
    }

    /// Display order is top-first; Metal draws bottom-first.
    private static func makeLayers(
        build: CompositionBuild,
        start: RationalTime,
        end: RationalTime,
        activeTransition: TransitionBuild?
    ) -> [MetalInstructionLayer] {
        var layers: [MetalInstructionLayer] = []
        for track in build.videoTracks.reversed() {
            if let activeTransition, activeTransition.toTrackID == track.trackID {
                layers.append(.transition(transitionLayer(activeTransition)))
                continue
            }
            guard
                let built = track.segments.first(where: {
                    $0.segment.destRange.start <= start
                        && end <= $0.segment.destRange.end
                })
            else {
                continue
            }
            layers.append(
                .video(
                    MetalRenderLayer(
                        trackID: track.trackID,
                        transform: built.segment.transform,
                        blendMode: built.segment.blendMode,
                        preferredTransform: built.preferredTransform,
                        animation: built.segment.animation,
                        clipStart: MediaTime.cmTime(built.segment.destRange.start)
                    )
                )
            )
        }
        return layers
    }

    private static func transitionLayer(
        _ transition: TransitionBuild
    ) -> MetalTransitionLayer {
        MetalTransitionLayer(
            fromTrackID: transition.trackID,
            toTrackID: transition.toTrackID,
            fromPreferredTransform: transition.fromPreferredTransform,
            toPreferredTransform: transition.toPreferredTransform,
            kind: transition.kind,
            start: MediaTime.cmTime(transition.start),
            duration: MediaTime.cmTime(transition.duration)
        )
    }
}
