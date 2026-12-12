/// One point on a clip's volume automation curve. `gain` is a linear
/// multiplier in `0...1`; the clip's static `gain` and fades multiply with it.
public struct AudioKeyframe: Hashable, Sendable, Codable {
    public let time: RationalTime
    public let gain: Double
    public let easing: KeyframeEasing

    public init(
        time: RationalTime,
        gain: Double,
        easing: KeyframeEasing = .linear
    ) throws(TimelineModelError) {
        guard time >= .zero, gain.isFinite, (0...1).contains(gain) else {
            throw .invalidAudio
        }
        self.time = time
        self.gain = gain
        self.easing = easing
    }

    private enum CodingKeys: String, CodingKey {
        case time
        case gain
        case easing
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                time: container.decode(RationalTime.self, forKey: .time),
                gain: container.decode(Double.self, forKey: .gain),
                easing: container.decodeIfPresent(
                    KeyframeEasing.self,
                    forKey: .easing
                ) ?? .linear
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .gain,
                in: container,
                debugDescription: "Invalid audio keyframe: \(error)"
            )
        }
    }
}

/// Per-clip audio level, fades, and volume automation.
///
/// The renderer uses a linear gain because `AVAudioMix` volumes are linear and
/// bounded to `0...1`. Positive dB boost needs a real audio DSP stage and is
/// intentionally not exposed yet.
public struct ClipAudioSettings: Hashable, Sendable, Codable {
    public let gain: Double
    public let fadeIn: RationalTime
    public let fadeOut: RationalTime
    public let volumeKeyframes: [AudioKeyframe]

    public static let unity = ClipAudioSettings(uncheckedGain: 1)

    public init(
        gain: Double = 1,
        fadeIn: RationalTime = .zero,
        fadeOut: RationalTime = .zero,
        volumeKeyframes: [AudioKeyframe] = []
    ) throws(TimelineModelError) {
        guard gain.isFinite, (0...1).contains(gain), fadeIn >= .zero, fadeOut >= .zero else {
            throw .invalidAudio
        }
        var previous: RationalTime?
        for keyframe in volumeKeyframes {
            if let previous, keyframe.time <= previous {
                throw .invalidAudio
            }
            previous = keyframe.time
        }
        self.init(
            checkedGain: gain,
            fadeIn: fadeIn,
            fadeOut: fadeOut,
            volumeKeyframes: volumeKeyframes
        )
    }

    private init(
        checkedGain: Double,
        fadeIn: RationalTime,
        fadeOut: RationalTime,
        volumeKeyframes: [AudioKeyframe]
    ) {
        self.gain = checkedGain
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.volumeKeyframes = volumeKeyframes
    }

    private init(uncheckedGain: Double) {
        self.init(
            checkedGain: uncheckedGain,
            fadeIn: .zero,
            fadeOut: .zero,
            volumeKeyframes: []
        )
    }

    public var isUnity: Bool { self == .unity }

    public func isValid(for duration: RationalTime) -> Bool {
        fadeIn <= duration
            && fadeOut <= duration
            && volumeKeyframes.allSatisfy { $0.time <= duration }
    }

    /// The combined static gain, fade, and automation multiplier at a clip-local
    /// time. The result is always in `0...1`.
    public func gain(at time: RationalTime, duration: RationalTime) -> Double {
        var result = gain
        if fadeIn > .zero, time < fadeIn {
            result *= time.doubleSeconds / fadeIn.doubleSeconds
        }
        if fadeOut > .zero {
            let total = duration.doubleSeconds
            let fadeStart = total - fadeOut.doubleSeconds
            if time.doubleSeconds > fadeStart {
                result *= (total - time.doubleSeconds) / fadeOut.doubleSeconds
            }
        }
        if !volumeKeyframes.isEmpty {
            let samples = volumeKeyframes.map {
                KeyframeSample(time: $0.time, value: $0.gain, easing: $0.easing)
            }
            result *= interpolate(samples, at: time) ?? 1
        }
        return min(max(result, 0), 1)
    }

    public func windowed(_ range: TimeRange, oldDuration: RationalTime) throws -> ClipAudioSettings {
        let keyframes = try windowedKeyframes(range)
        let headRemoved = range.start
        let tailRemoved = try oldDuration - range.end
        let newFadeIn = try adjustedFade(fadeIn, removed: headRemoved, duration: range.duration)
        let newFadeOut = try adjustedFade(fadeOut, removed: tailRemoved, duration: range.duration)
        let result = try ClipAudioSettings(
            gain: gain,
            fadeIn: newFadeIn,
            fadeOut: newFadeOut,
            volumeKeyframes: keyframes
        )
        return result
    }

    func mappingTimes(
        _ transform: (RationalTime) throws -> RationalTime
    ) throws -> ClipAudioSettings {
        try ClipAudioSettings(
            gain: gain,
            fadeIn: transform(fadeIn),
            fadeOut: transform(fadeOut),
            volumeKeyframes: volumeKeyframes.map { keyframe in
                try AudioKeyframe(
                    time: transform(keyframe.time),
                    gain: keyframe.gain,
                    easing: keyframe.easing
                )
            }
        )
    }

    private func windowedKeyframes(
        _ range: TimeRange
    ) throws -> [AudioKeyframe] {
        guard !volumeKeyframes.isEmpty else {
            return []
        }
        let samples = volumeKeyframes.map {
            KeyframeSample(time: $0.time, value: $0.gain, easing: $0.easing)
        }
        let startValue = interpolate(samples, at: range.start)
            ?? volumeKeyframes[0].gain
        let endValue = interpolate(samples, at: range.end)
            ?? volumeKeyframes[0].gain
        let activeEasing = volumeKeyframes.last(where: { $0.time <= range.start })?.easing
            ?? volumeKeyframes[0].easing

        var windowed: [AudioKeyframe] = [
            try AudioKeyframe(
                time: .zero,
                gain: startValue,
                easing: activeEasing
            )
        ]
        for keyframe in volumeKeyframes
        where range.start < keyframe.time && keyframe.time < range.end {
            windowed.append(
                try AudioKeyframe(
                    time: keyframe.time - range.start,
                    gain: keyframe.gain,
                    easing: keyframe.easing
                )
            )
        }
        windowed.append(
            try AudioKeyframe(
                time: range.duration,
                gain: endValue,
                easing: .linear
            )
        )
        return windowed
    }

    private func adjustedFade(
        _ fade: RationalTime,
        removed: RationalTime,
        duration: RationalTime
    ) throws -> RationalTime {
        // The model has one fade per boundary, so revealing new head or tail
        // media cannot keep an older interior fade. Extending drops it.
        guard removed >= .zero else {
            return .zero
        }
        let candidate = try fade - removed
        return min(max(candidate, .zero), duration)
    }

    private enum CodingKeys: String, CodingKey {
        case gain
        case fadeIn
        case fadeOut
        case volumeKeyframes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                gain: container.decodeIfPresent(Double.self, forKey: .gain) ?? 1,
                fadeIn: container.decodeIfPresent(RationalTime.self, forKey: .fadeIn)
                    ?? .zero,
                fadeOut: container.decodeIfPresent(RationalTime.self, forKey: .fadeOut)
                    ?? .zero,
                volumeKeyframes: container.decodeIfPresent(
                    [AudioKeyframe].self,
                    forKey: .volumeKeyframes
                ) ?? []
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .gain,
                in: container,
                debugDescription: "Invalid clip audio settings: \(error)"
            )
        }
    }

    /// Defaults are omitted so clips without audio shaping stay compact.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if gain != 1 {
            try container.encode(gain, forKey: .gain)
        }
        if fadeIn != .zero {
            try container.encode(fadeIn, forKey: .fadeIn)
        }
        if fadeOut != .zero {
            try container.encode(fadeOut, forKey: .fadeOut)
        }
        if !volumeKeyframes.isEmpty {
            try container.encode(volumeKeyframes, forKey: .volumeKeyframes)
        }
    }
}
