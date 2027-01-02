import TimelineCore

/// One expanded layer set in root composition time.
private struct PlanExpansion {
    var videoLayers: [[CompositionSegment]] = []
    var audioLayers: [[CompositionSegment]] = []
    var embeddedAudioLayers: [[CompositionSegment]] = []
}

/// Position of one sequence inside the composition. Carrying this as a value
/// keeps recursive calls short and makes the child window explicit.
private struct ExpansionContext {
    var offset: RationalTime
    var window: TimeRange
    var depth: Int
    var stack: Set<SequenceID>
    var includeAudio: Bool
}

/// Expands nested sequence clips into leaf layers.
///
/// A nested clip is a window onto another sequence: its `sourceRange` selects
/// child time and its `destRange` places that window on the parent timeline.
/// Only the window's leaf frames are emitted, so trimming a nested clip never
/// mutates the child sequence.
struct NestedPlanBuilder {
    let sequences: [SequenceID: Sequence]

    func make(sequence: Sequence) throws -> CompositionPlan {
        let context = ExpansionContext(
            offset: .zero,
            window: try TimeRange(start: .zero, end: sequence.duration),
            depth: 0,
            stack: [sequence.id],
            includeAudio: true
        )
        let expansion = try expand(sequence: sequence, context: context)
        return CompositionPlan(
            videoSegments: try CompositionPlan.flattenVideo(
                layers: expansion.videoLayers
            ),
            videoTracks: expansion.videoLayers,
            audioTracks: expansion.audioLayers,
            embeddedAudioTracks: expansion.embeddedAudioLayers,
            duration: sequence.duration
        )
    }

    private func expand(
        sequence: Sequence,
        context: ExpansionContext
    ) throws -> PlanExpansion {
        guard context.depth <= Project.maxNestingDepth else {
            throw RenderPipelineError.nestedSequenceTooDeep
        }
        var result = PlanExpansion()
        for track in sequence.tracks {
            switch track.kind {
            case .video:
                let audio = context.includeAudio && !track.isMuted
                guard !track.isHidden || audio else { continue }
                var trackContext = context
                trackContext.includeAudio = audio
                let expansion = try expandVideoTrack(
                    track,
                    includePicture: !track.isHidden,
                    context: trackContext
                )
                result.videoLayers += expansion.videoLayers
                result.audioLayers += expansion.audioLayers
                result.embeddedAudioLayers += expansion.embeddedAudioLayers
            case .audio:
                guard context.includeAudio, !track.isMuted else { continue }
                let expansion = try expandAudioTrack(track, context: context)
                result.audioLayers += expansion.audioLayers
                result.embeddedAudioLayers += expansion.embeddedAudioLayers
            }
        }
        return result
    }

    private func expandVideoTrack(
        _ track: Track,
        includePicture: Bool,
        context: ExpansionContext
    ) throws -> PlanExpansion {
        var layers: [[CompositionSegment]] = []
        var ownEmbedded: [CompositionSegment] = []
        var expansion = PlanExpansion()

        for (index, clip) in track.clips.enumerated() {
            guard let visible = expandedVisibleRange(of: clip, in: context.window) else {
                continue
            }
            if clip.sourceKind == .sequence {
                let childExpansion = try nestedExpansion(
                    of: clip,
                    visible: visible,
                    context: context
                )
                if includePicture {
                    mergeExpanded(childExpansion.videoLayers, into: &layers)
                }
                expansion.audioLayers += childExpansion.audioLayers
                expansion.embeddedAudioLayers += childExpansion.embeddedAudioLayers
                continue
            }
            let next = index + 1 < track.clips.count
                ? track.clips[index + 1]
                : nil
            let segment = try leaf(
                for: clip,
                visible: visible,
                context: context,
                keepsTransition: keepsExpandedTransition(
                    clip,
                    next: next,
                    visible: visible,
                    window: context.window
                )
            )
            if includePicture {
                appendExpanded(segment, to: &layers)
            }
            if context.includeAudio,
               clip.sourceKind == .video,
               clip.audioMode == .embedded {
                ownEmbedded.append(segment)
            }
        }

        if !ownEmbedded.isEmpty {
            expansion.embeddedAudioLayers.append(ownEmbedded)
        }
        expansion.videoLayers = layers.map { layer in
            layer.sorted { $0.destRange.start < $1.destRange.start }
        }
        return expansion
    }

    private func expandAudioTrack(
        _ track: Track,
        context: ExpansionContext
    ) throws -> PlanExpansion {
        var expansion = PlanExpansion()
        var own: [CompositionSegment] = []
        for clip in track.clips {
            guard let visible = expandedVisibleRange(of: clip, in: context.window) else {
                continue
            }
            if clip.sourceKind == .sequence {
                let childExpansion = try nestedExpansion(
                    of: clip,
                    visible: visible,
                    context: context
                )
                expansion.audioLayers += childExpansion.audioLayers
                expansion.embeddedAudioLayers += childExpansion.embeddedAudioLayers
                continue
            }
            own.append(
                try leaf(
                    for: clip,
                    visible: visible,
                    context: context,
                    keepsTransition: false
                )
            )
        }
        if !own.isEmpty {
            expansion.audioLayers.append(own)
        }
        return expansion
    }

    private func nestedExpansion(
        of clip: Clip,
        visible: TimeRange,
        context: ExpansionContext
    ) throws -> PlanExpansion {
        guard
            let childID = clip.nestedSequenceID,
            let child = sequences[childID]
        else {
            throw RenderPipelineError.missingNestedSequence(
                clip.nestedSequenceID ?? SequenceID()
            )
        }
        guard !context.stack.contains(childID) else {
            throw RenderPipelineError.nestedSequenceCycle(childID)
        }
        var childContext = context
        childContext.offset = try context.offset
            + (visible.start - context.window.start)
        childContext.window = try expandedSourceWindow(for: clip, visible: visible)
        childContext.depth += 1
        childContext.stack.insert(childID)
        childContext.includeAudio = context.includeAudio
            && clip.audioMode == .embedded
        return try expand(sequence: child, context: childContext)
    }

    /// Restricts a clip's placement to the visible window without touching the
    /// child sequence. Head trims window keyframes and automation so they stay
    /// on the same media frames.
    private func leaf(
        for clip: Clip,
        visible: TimeRange,
        context: ExpansionContext,
        keepsTransition: Bool
    ) throws -> CompositionSegment {
        let localStart = try visible.start - clip.destRange.start
        let localEnd = try visible.end - clip.destRange.start
        let isTruncated = localStart > .zero || visible.end < clip.destRange.end
        let localWindow = try TimeRange(start: localStart, end: localEnd)
        let animation = isTruncated
            ? try clip.animation?.windowed(localWindow)
            : clip.animation
        let audio = isTruncated
            ? try clip.audio.windowed(
                localWindow,
                oldDuration: clip.destRange.duration
            )
            : clip.audio
        let masks = isTruncated
            ? try clip.masks.map {
                try $0.windowed(localWindow, oldDuration: clip.destRange.duration)
            }
            : clip.masks
        let sourceStart = try clip.sourceRange.start
            + clip.speed.sourceDuration(forDestination: localStart)
        let sourceEnd = try clip.sourceRange.start
            + clip.speed.sourceDuration(forDestination: localEnd)

        return CompositionSegment(
            assetID: clip.assetID,
            sourceKind: clip.sourceKind,
            text: clip.text,
            sourceRange: try TimeRange(start: sourceStart, end: sourceEnd),
            destRange: try TimeRange(
                start: context.offset + (visible.start - context.window.start),
                end: context.offset + (visible.end - context.window.start)
            ),
            transform: clip.transform,
            blendMode: clip.blendMode,
            transitionOut: keepsTransition ? clip.transitionOut : nil,
            speed: clip.speed,
            animation: animation,
            audio: audio,
            color: clip.color,
            lut: clip.lut,
            chromaKey: clip.chromaKey,
            secondaryGrade: clip.secondaryGrade,
            masks: masks,
            effects: clip.effects
        )
    }
}

private func appendExpanded(
        _ segment: CompositionSegment,
        to layers: inout [[CompositionSegment]]
    ) {
        if layers.isEmpty {
            layers.append([])
        }
        layers[0].append(segment)
    }

private func mergeExpanded(
        _ childLayers: [[CompositionSegment]],
        into layers: inout [[CompositionSegment]]
    ) {
        for (index, layer) in childLayers.enumerated() {
            while layers.count <= index {
                layers.append([])
            }
            layers[index].append(contentsOf: layer)
        }
    }

private func expandedVisibleRange(
        of clip: Clip,
        in window: TimeRange
    ) -> TimeRange? {
        let start = max(clip.destRange.start, window.start)
        let end = min(clip.destRange.end, window.end)
        guard start < end else { return nil }
        return try? TimeRange(start: start, end: end)
    }

private func expandedSourceWindow(
        for clip: Clip,
        visible: TimeRange
    ) throws -> TimeRange {
        let localStart = try visible.start - clip.destRange.start
        let start = try clip.sourceRange.start
            + clip.speed.sourceDuration(forDestination: localStart)
        return try TimeRange(start: start, end: start + visible.duration)
    }

    /// A transition survives only when its whole destination clip is inside
    /// the visible window; otherwise the shader would sample missing frames.
private func keepsExpandedTransition(
        _ clip: Clip,
        next: Clip?,
        visible: TimeRange,
        window: TimeRange
    ) -> Bool {
        guard
            clip.transitionOut != nil,
            visible.end == clip.destRange.end,
            clip.destRange.end < window.end,
            let next,
            next.destRange.start == clip.destRange.end,
            next.destRange.end <= window.end
        else {
            return false
        }
        return true
    }
