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
        for track in build.videoTracks.reversed() {
            if let activeTransition, activeTransition.toTrackID == track.trackID {
                layers.append(
                    .transition(transitionLayer(activeTransition, luts: build.luts))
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
                settings: settings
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
        settings: RenderSettings
    ) -> MetalRenderLayer? {
        let segment = built.segment
        var stillImage: CGImage?
        var imageKey: String?
        switch segment.sourceKind {
        case .video:
            guard trackID != nil else { return nil }
        case .image:
            guard let image = build.images[segment.assetID] else { return nil }
            stillImage = image
            imageKey = "image-\(segment.assetID)"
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
                return nil
            }
            stillImage = image
            imageKey = "text-\(text.hashValue)-\(settings.width)x\(settings.height)"
        }
        return MetalRenderLayer(
            trackID: trackID,
            stillImage: stillImage,
            imageKey: imageKey,
            transform: segment.transform,
            blendMode: segment.blendMode,
            preferredTransform: built.preferredTransform,
            animation: segment.animation,
            clipStart: MediaTime.cmTime(segment.destRange.start),
            color: segment.color,
            lut: segment.lut.flatMap { build.luts[$0.path] },
            lutStrength: Float(segment.lut?.strength ?? 1),
            chromaKey: segment.chromaKey,
            mask: MaskRasterizer.coverage(masks: segment.masks)
        )
    }

    private static func transitionLayer(
        _ transition: TransitionBuild,
        luts: [String: LUTTable]
    ) -> MetalTransitionLayer {
        MetalTransitionLayer(
            fromTrackID: transition.trackID,
            toTrackID: transition.toTrackID,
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
            fromMask: MaskRasterizer.coverage(
                masks: transition.fromSegment.masks
            ),
            toMask: MaskRasterizer.coverage(
                masks: transition.toSegment.masks
            ),
            kind: transition.kind,
            start: MediaTime.cmTime(transition.start),
            duration: MediaTime.cmTime(transition.duration)
        )
    }
}
