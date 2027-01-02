// swiftlint:disable type_body_length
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
            duration: plan.duration,
            settings: settings
        )
        return videoComposition
    }

    static func makeInstructions(
        build: CompositionBuild,
        duration: RationalTime,
        settings: RenderSettings
    ) -> [AVVideoCompositionInstructionProtocol] {
        let boundaries = boundaries(build: build, duration: duration)
        return (0..<(boundaries.count - 1)).compactMap { index in
            makeInstruction(
                build: build,
                start: boundaries[index],
                end: boundaries[index + 1],
                settings: settings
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
                for mask in built.segment.masks {
                    for keyframe in mask.keyframes {
                        if let destination = try? built.segment.destRange.start
                            + keyframe.time,
                           built.segment.destRange.start <= destination,
                           destination <= built.segment.destRange.end {
                            boundarySet.insert(destination)
                        }
                    }
                }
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
        end: RationalTime,
        settings: RenderSettings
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
                activeTransition: transition,
                settings: settings
            ),
            baseTrackID: build.baseTrackID
        )
    }

    /// Display order is top-first; Metal draws bottom-first.
    private static func makeLayers(
        build: CompositionBuild,
        start: RationalTime,
        end: RationalTime,
        activeTransition: TransitionBuild?,
        settings: RenderSettings
    ) -> [MetalInstructionLayer] {
        var layers: [MetalInstructionLayer] = []
        for index in build.videoTracks.indices.reversed() {
            let track = build.videoTracks[index]
            if let activeTransition, activeTransition.toTrackIndex == index {
                layers.append(
                    .transition(
                        transitionLayer(
                            activeTransition,
                            build: build,
                            settings: settings,
                            at: start
                        )
                    )
                )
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
            if let layer = renderLayer(
                built: built,
                trackID: track.trackID,
                build: build,
                settings: settings,
                at: start
            ) {
                layers.append(.video(layer))
            }
        }
        return layers
    }

    private static func renderLayer(
        built: VideoSegmentBuild,
        trackID: CMPersistentTrackID?,
        build: CompositionBuild,
        settings: RenderSettings,
        at time: RationalTime
    ) -> MetalRenderLayer? {
        let segment = built.segment
        if segment.sourceKind == .video, trackID == nil {
            return nil
        }
        let still = stillImage(
            for: segment,
            build: build,
            settings: settings
        )
        if segment.sourceKind != .video, still.image == nil {
            return nil
        }
        let localTime = (try? time - segment.destRange.start) ?? .zero
        return MetalRenderLayer(
            trackID: trackID,
            stillImage: still.image,
            imageKey: still.key,
            transform: segment.transform,
            blendMode: segment.blendMode,
            preferredTransform: built.preferredTransform,
            animation: segment.animation,
            clipStart: MediaTime.cmTime(segment.destRange.start),
            color: segment.color,
            lut: segment.lut.flatMap { build.luts[$0.path] },
            lutStrength: Float(segment.lut?.strength ?? 1),
            chromaKey: segment.chromaKey,
            secondary: segment.secondaryGrade,
            effects: segment.effects,
            mask: MaskRasterizer.coverage(
                masks: segment.masks,
                at: localTime,
                duration: segment.destRange.duration
            )
        )
    }

    private static func stillImage(
        for segment: CompositionSegment,
        build: CompositionBuild,
        settings: RenderSettings
    ) -> (image: CGImage?, key: String?) {
        switch segment.sourceKind {
        case .video:
            return (nil, nil)
        case .image:
            return (
                build.images[segment.assetID],
                "image-\(segment.assetID)"
            )
        case .sequence:
            return (nil, nil)
        case .text:
            guard
                let text = segment.text,
                let image = TextRasterizer.image(
                    text: text,
                    size: CGSize(
                        width: settings.width,
                        height: settings.height
                    )
                )
            else {
                return (nil, nil)
            }
            return (
                image,
                "text-\(text.hashValue)-\(settings.width)x\(settings.height)"
            )
        }
    }

    private static func transitionLayer(
        _ transition: TransitionBuild,
        build: CompositionBuild,
        settings: RenderSettings,
        at time: RationalTime
    ) -> MetalTransitionLayer {
        let luts = build.luts
        let fromStill = stillImage(
            for: transition.fromSegment,
            build: build,
            settings: settings
        )
        let toStill = stillImage(
            for: transition.toSegment,
            build: build,
            settings: settings
        )
        return MetalTransitionLayer(
            fromTrackID: transition.fromTrackID,
            toTrackID: transition.toTrackID,
            fromStillImage: fromStill.image,
            fromImageKey: fromStill.key,
            toStillImage: toStill.image,
            toImageKey: toStill.key,
            fromPreferredTransform: transition.fromPreferredTransform,
            toPreferredTransform: transition.toPreferredTransform,
            fromColor: transition.fromSegment.color,
            toColor: transition.toSegment.color,
            fromLUT: transition.fromSegment.lut.flatMap { luts[$0.path] },
            toLUT: transition.toSegment.lut.flatMap { luts[$0.path] },
            fromLUTStrength: Float(
                transition.fromSegment.lut?.strength ?? 1
            ),
            toLUTStrength: Float(transition.toSegment.lut?.strength ?? 1),
            fromChromaKey: transition.fromSegment.chromaKey,
            toChromaKey: transition.toSegment.chromaKey,
            fromSecondary: transition.fromSegment.secondaryGrade,
            toSecondary: transition.toSegment.secondaryGrade,
            fromEffects: transition.fromSegment.effects,
            toEffects: transition.toSegment.effects,
            fromMask: MaskRasterizer.coverage(
                masks: transition.fromSegment.masks,
                at: (try? time - transition.fromSegment.destRange.start) ?? .zero,
                duration: transition.fromSegment.destRange.duration
            ),
            toMask: MaskRasterizer.coverage(
                masks: transition.toSegment.masks,
                at: (try? time - transition.toSegment.destRange.start) ?? .zero,
                duration: transition.toSegment.destRange.duration
            ),
            kind: transition.kind,
            start: MediaTime.cmTime(transition.start),
            duration: MediaTime.cmTime(transition.duration)
        )
    }
}

// swiftlint:enable type_body_length
