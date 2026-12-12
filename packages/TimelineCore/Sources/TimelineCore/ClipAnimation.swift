import Foundation

/// A curve used between two keyframes. The easing belongs to the keyframe at
/// the start of the interval, matching how animation editors expose curves.
public enum KeyframeEasing: String, CaseIterable, Hashable, Sendable, Codable {
    case linear
    case easeIn
    case easeOut
    case easeInOut

    /// Maps normalized progress through the interval to normalized value
    /// progress. Inputs are clamped so render-time rounding cannot overshoot.
    public func progress(_ fraction: Double) -> Double {
        let value = min(max(fraction, 0), 1)
        switch self {
        case .linear:
            return value
        case .easeIn:
            return value * value
        case .easeOut:
            return 1 - (1 - value) * (1 - value)
        case .easeInOut:
            return value * value * (3 - 2 * value)
        }
    }
}

/// One animatable field of `ClipTransform`.
public enum ClipTransformProperty: String, CaseIterable, Hashable, Sendable, Codable {
    case positionX
    case positionY
    case scale
    case rotationDegrees
    case opacity

    func accepts(_ value: Double) -> Bool {
        guard value.isFinite else {
            return false
        }
        switch self {
        case .scale:
            return value > 0
        case .opacity:
            return (0...1).contains(value)
        case .positionX, .positionY, .rotationDegrees:
            return true
        }
    }
}

public struct TransformKeyframe: Hashable, Sendable, Codable {
    public let time: RationalTime
    public let value: Double
    public let easing: KeyframeEasing

    public init(
        time: RationalTime,
        value: Double,
        easing: KeyframeEasing = .linear
    ) throws(TimelineModelError) {
        guard time >= .zero, value.isFinite else {
            throw .invalidAnimation
        }
        self.time = time
        self.value = value
        self.easing = easing
    }

    private enum CodingKeys: String, CodingKey {
        case time
        case value
        case easing
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                time: container.decode(RationalTime.self, forKey: .time),
                value: container.decode(Double.self, forKey: .value),
                easing: container.decodeIfPresent(
                    KeyframeEasing.self,
                    forKey: .easing
                ) ?? .linear
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .value,
                in: container,
                debugDescription: "Invalid transform keyframe: \(error)"
            )
        }
    }
}

public struct TransformTrack: Hashable, Sendable, Codable {
    public let property: ClipTransformProperty
    public let keyframes: [TransformKeyframe]

    public init(
        property: ClipTransformProperty,
        keyframes: [TransformKeyframe]
    ) throws(TimelineModelError) {
        guard !keyframes.isEmpty else {
            throw .invalidAnimation
        }
        var previous: RationalTime?
        for keyframe in keyframes {
            if let previous, keyframe.time <= previous {
                throw .invalidAnimation
            }
            guard property.accepts(keyframe.value) else {
                throw .invalidAnimation
            }
            previous = keyframe.time
        }
        self.property = property
        self.keyframes = keyframes
    }

    /// The held value before the first keyframe, the interpolated value in the
    /// middle, and the last value after the final keyframe.
    public func value(at time: RationalTime) -> Double {
        guard let first = keyframes.first, let last = keyframes.last else {
            return 0
        }
        if time <= first.time {
            return first.value
        }
        if time >= last.time {
            return last.value
        }
        let samples = keyframes.map {
            KeyframeSample(time: $0.time, value: $0.value, easing: $0.easing)
        }
        return interpolate(samples, at: time) ?? last.value
    }

    func windowed(_ range: TimeRange) throws -> TransformTrack {
        let samples = keyframes.map {
            KeyframeSample(time: $0.time, value: $0.value, easing: $0.easing)
        }
        let startValue = interpolate(samples, at: range.start) ?? keyframes[0].value
        let endValue = interpolate(samples, at: range.end) ?? keyframes[0].value
        let activeEasing = keyframes.last(where: { $0.time <= range.start })?.easing
            ?? keyframes[0].easing

        var windowed: [TransformKeyframe] = [
            try TransformKeyframe(
                time: .zero,
                value: startValue,
                easing: activeEasing
            )
        ]
        for keyframe in keyframes where range.start < keyframe.time && keyframe.time < range.end {
            windowed.append(
                try TransformKeyframe(
                    time: keyframe.time - range.start,
                    value: keyframe.value,
                    easing: keyframe.easing
                )
            )
        }
        windowed.append(
            try TransformKeyframe(
                time: range.duration,
                value: endValue,
                easing: .linear
            )
        )
        return try TransformTrack(property: property, keyframes: windowed)
    }

    func mappingTimes(
        _ transform: (RationalTime) throws -> RationalTime
    ) throws -> TransformTrack {
        let mapped = try keyframes.map { keyframe in
            try TransformKeyframe(
                time: transform(keyframe.time),
                value: keyframe.value,
                easing: keyframe.easing
            )
        }
        return try TransformTrack(property: property, keyframes: mapped)
    }

    private enum CodingKeys: String, CodingKey {
        case property
        case keyframes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                property: container.decode(ClipTransformProperty.self, forKey: .property),
                keyframes: container.decode([TransformKeyframe].self, forKey: .keyframes)
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .keyframes,
                in: container,
                debugDescription: "Invalid transform track: \(error)"
            )
        }
    }
}

/// Per-clip transform animation. Properties without a track keep the clip's
/// still `transform` value, so authors can animate only what they need.
public struct ClipAnimation: Hashable, Sendable, Codable {
    public let tracks: [TransformTrack]

    public init(tracks: [TransformTrack]) throws(TimelineModelError) {
        guard !tracks.isEmpty else {
            throw .invalidAnimation
        }
        guard Set(tracks.map(\.property)).count == tracks.count else {
            throw .invalidAnimation
        }
        self.tracks = tracks
    }

    public func transform(base: ClipTransform, at time: RationalTime) -> ClipTransform {
        var result = base
        for track in tracks {
            let value = track.value(at: time)
            switch track.property {
            case .positionX:
                result.positionX = value
            case .positionY:
                result.positionY = value
            case .scale:
                result.scale = value
            case .rotationDegrees:
                result.rotationDegrees = value
            case .opacity:
                result.opacity = value
            }
        }
        return result
    }

    public func isValid(for duration: RationalTime) -> Bool {
        tracks.allSatisfy { track in
            track.keyframes.allSatisfy { $0.time <= duration }
        }
    }

    public func windowed(_ range: TimeRange) throws -> ClipAnimation {
        try ClipAnimation(tracks: tracks.map { try $0.windowed(range) })
    }

    func mappingTimes(
        _ transform: (RationalTime) throws -> RationalTime
    ) throws -> ClipAnimation {
        try ClipAnimation(tracks: tracks.map { try $0.mappingTimes(transform) })
    }

    private enum CodingKeys: String, CodingKey {
        case tracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(tracks: container.decode([TransformTrack].self, forKey: .tracks))
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .tracks,
                in: container,
                debugDescription: "Invalid clip animation: \(error)"
            )
        }
    }
}

struct KeyframeSample {
    let time: RationalTime
    let value: Double
    let easing: KeyframeEasing
}

/// Shared interpolation for transform and audio keyframes.
func interpolate(_ samples: [KeyframeSample], at time: RationalTime) -> Double? {
    guard let first = samples.first, let last = samples.last else {
        return nil
    }
    if time <= first.time {
        return first.value
    }
    if time >= last.time {
        return last.value
    }

    var index = 0
    for (offset, sample) in samples.enumerated() where sample.time <= time {
        index = offset
    }
    let start = samples[index]
    let end = samples[index + 1]
    let elapsed = time.doubleSeconds - start.time.doubleSeconds
    let span = end.time.doubleSeconds - start.time.doubleSeconds
    guard span > 0 else {
        return end.value
    }
    let progress = start.easing.progress(elapsed / span)
    return start.value + (end.value - start.value) * progress
}

extension RationalTime {
    var doubleSeconds: Double {
        Double(num) / Double(den)
    }
}
