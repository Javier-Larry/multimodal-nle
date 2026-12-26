import AVFoundation
import CoreMedia
import TimelineCore

extension AVCompositionBuilder {
    /// Builds one audio mix for preview and export.
    ///
    /// A mix is needed when more than one track must be summed, or when a clip
    /// asks for gain, fades, or volume automation. Ramps are subdivided so
    /// eased automation follows a curve even though `AVAudioMix` only offers
    /// linear segments.
    static func makeAudioMix(build: CompositionBuild) -> AVAudioMix? {
        guard !build.audioTracks.isEmpty else {
            return nil
        }
        let needsProcessing = build.audioTracks.count > 1
            || build.audioTracks.contains { track in
                track.segments.contains {
                    !$0.audio.isUnity || $0.transitionOut != nil
                }
            }
        guard needsProcessing else {
            return nil
        }

        let mix = AVMutableAudioMix()
        mix.inputParameters = build.audioTracks.compactMap { built in
            guard
                let compositionTrack = build.composition.track(
                    withTrackID: built.trackID
                )
            else {
                return nil
            }
            let parameters = AVMutableAudioMixInputParameters(track: compositionTrack)
            for (index, segment) in built.segments.enumerated() {
                let previous = index > 0 ? built.segments[index - 1] : nil
                let incoming = incomingCrossfade(
                    previous: previous,
                    current: segment
                )
                addRamps(
                    for: segment,
                    incomingCrossfade: incoming,
                    to: parameters
                )
            }
            return parameters
        }
        return mix.inputParameters.isEmpty ? nil : mix
    }

    /// The incoming clip fades in over the previous clip's outgoing
    /// transition duration when both clips are adjacent on the same track.
    private static func incomingCrossfade(
        previous: CompositionSegment?,
        current: CompositionSegment
    ) -> RationalTime? {
        guard let previous,
              let transition = previous.transitionOut,
              previous.destRange.end == current.destRange.start
        else {
            return nil
        }
        return transition.duration
    }

    private static func addRamps(
        for segment: CompositionSegment,
        incomingCrossfade: RationalTime?,
        to parameters: AVMutableAudioMixInputParameters
    ) {
        let outgoing = segment.transitionOut?.duration
        // A prior clip's ramp can leave the input attenuated. Reset at the
        // start of an unshaped clip so automation never leaks across a cut.
        guard !segment.audio.isUnity
            || outgoing != nil
            || incomingCrossfade != nil
        else {
            parameters.setVolume(
                1,
                at: MediaTime.cmTime(segment.destRange.start)
            )
            return
        }
        let breakpoints = breakpoints(
            for: segment,
            incomingCrossfade: incomingCrossfade
        )
        guard breakpoints.count > 1 else {
            return
        }
        for pair in zip(breakpoints, breakpoints.dropFirst()) {
            addRamps(
                from: pair.0,
                to: pair.1,
                segment: segment,
                incomingCrossfade: incomingCrossfade,
                parameters: parameters
            )
        }
    }

    private static func addRamps(
        from start: RationalTime,
        to end: RationalTime,
        segment: CompositionSegment,
        incomingCrossfade: RationalTime?,
        parameters: AVMutableAudioMixInputParameters
    ) {
        // AVAudioMix only interpolates linearly. Sixteen steps make an eased
        // gain curve smooth at normal clip lengths without building one ramp
        // per audio sample.
        let steps = 16
        let total = MediaTime.cmTime(end) - MediaTime.cmTime(start)
        guard total > .zero else {
            return
        }
        for index in 0..<steps {
            let lower = Double(index) / Double(steps)
            let upper = Double(index + 1) / Double(steps)
            let rampStart = MediaTime.cmTime(start)
                + CMTimeMultiplyByFloat64(total, multiplier: lower)
            let rampEnd = MediaTime.cmTime(start)
                + CMTimeMultiplyByFloat64(total, multiplier: upper)
            let startGain = gain(
                at: rampStart,
                segment: segment,
                incomingCrossfade: incomingCrossfade
            )
            let endGain = gain(
                at: rampEnd,
                segment: segment,
                incomingCrossfade: incomingCrossfade
            )
            parameters.setVolumeRamp(
                fromStartVolume: Float(startGain),
                toEndVolume: Float(endGain),
                timeRange: CMTimeRange(start: rampStart, duration: rampEnd - rampStart)
            )
        }
    }

    private static func gain(
        at time: CMTime,
        segment: CompositionSegment,
        incomingCrossfade: RationalTime? = nil
    ) -> Double {
        let local = MediaTime.rationalTime(
            time - MediaTime.cmTime(segment.destRange.start)
        ) ?? .zero
        var result = segment.audio.gain(
            at: local,
            duration: segment.destRange.duration
        )
        let localSeconds = Double(local.num) / Double(local.den)
        let durationSeconds = Double(segment.destRange.duration.num)
            / Double(segment.destRange.duration.den)
        let outgoing = segment.transitionOut.map {
            Double($0.duration.num) / Double($0.duration.den)
        }
        let incoming = incomingCrossfade.map {
            Double($0.num) / Double($0.den)
        }
        result *= Self.crossfadeFactor(
            localSeconds: localSeconds,
            durationSeconds: durationSeconds,
            outgoing: outgoing,
            incoming: incoming
        )
        return min(max(result, 0), 1)
    }

    /// Equal-power crossfade envelope: outgoing cosine, incoming sine, chosen
    /// so overlapping halves sum to constant power.
    nonisolated static func crossfadeFactor(
        localSeconds: Double,
        durationSeconds: Double,
        outgoing: Double?,
        incoming: Double?
    ) -> Double {
        var factor = 1.0
        if let outgoing, outgoing > 0,
           localSeconds > durationSeconds - outgoing {
            let progress = min(
                max((localSeconds - (durationSeconds - outgoing)) / outgoing, 0),
                1
            )
            factor *= cos(progress * .pi / 2)
        }
        if let incoming, incoming > 0, localSeconds < incoming {
            let progress = min(max(localSeconds / incoming, 0), 1)
            factor *= sin(progress * .pi / 2)
        }
        return factor
    }

    private static func breakpoints(
        for segment: CompositionSegment,
        incomingCrossfade: RationalTime? = nil
    ) -> [RationalTime] {
        let start = segment.destRange.start
        let end = segment.destRange.end
        var times = [start, end]
        if segment.audio.fadeIn > .zero {
            times.append((try? start + segment.audio.fadeIn) ?? start)
        }
        if segment.audio.fadeOut > .zero {
            times.append((try? end - segment.audio.fadeOut) ?? end)
        }
        for keyframe in segment.audio.volumeKeyframes {
            times.append((try? start + keyframe.time) ?? start)
        }
        if let outgoing = segment.transitionOut?.duration {
            times.append((try? end - outgoing) ?? end)
        }
        if let incoming = incomingCrossfade {
            times.append((try? start + incoming) ?? start)
        }
        return times.sorted().reduce(into: [RationalTime]()) { result, time in
            guard start <= time, time <= end, result.last != time else {
                return
            }
            result.append(time)
        }
    }
}
