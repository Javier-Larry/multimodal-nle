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
                track.segments.contains { !$0.audio.isUnity }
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
            for segment in built.segments {
                addRamps(for: segment, to: parameters)
            }
            return parameters
        }
        return mix.inputParameters.isEmpty ? nil : mix
    }

    private static func addRamps(
        for segment: CompositionSegment,
        to parameters: AVMutableAudioMixInputParameters
    ) {
        // A prior clip's ramp can leave the input attenuated. Reset at the
        // start of an unshaped clip so automation never leaks across a cut.
        guard !segment.audio.isUnity else {
            parameters.setVolume(
                1,
                at: MediaTime.cmTime(segment.destRange.start)
            )
            return
        }
        let breakpoints = breakpoints(for: segment)
        guard breakpoints.count > 1 else {
            return
        }
        for pair in zip(breakpoints, breakpoints.dropFirst()) {
            addRamps(
                from: pair.0,
                to: pair.1,
                segment: segment,
                parameters: parameters
            )
        }
    }

    private static func addRamps(
        from start: RationalTime,
        to end: RationalTime,
        segment: CompositionSegment,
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
            let startGain = gain(at: rampStart, segment: segment)
            let endGain = gain(at: rampEnd, segment: segment)
            parameters.setVolumeRamp(
                fromStartVolume: Float(startGain),
                toEndVolume: Float(endGain),
                timeRange: CMTimeRange(start: rampStart, duration: rampEnd - rampStart)
            )
        }
    }

    private static func gain(
        at time: CMTime,
        segment: CompositionSegment
    ) -> Double {
        let local = MediaTime.rationalTime(
            time - MediaTime.cmTime(segment.destRange.start)
        ) ?? .zero
        return segment.audio.gain(
            at: local,
            duration: segment.destRange.duration
        )
    }

    private static func breakpoints(
        for segment: CompositionSegment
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
        return times.sorted().reduce(into: [RationalTime]()) { result, time in
            guard start <= time, time <= end, result.last != time else {
                return
            }
            result.append(time)
        }
    }
}
