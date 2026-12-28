import EditTools
import Foundation
import TimelineCore

extension TemplateCompiler {
    static func musicTrack(
        plan: TemplatePlan,
        catalog: MediaCatalog
    ) throws -> Track? {
        guard let musicID = plan.musicAssetID,
              let music = catalog.asset(musicID),
              music.duration >= plan.totalDuration else {
            return nil
        }
        let range = try TimeRange(start: .zero, end: plan.totalDuration)
        let gain = plan.template == .review || plan.template == .tutorial
            || plan.template == .interview
            ? 0.22
            : 0.9
        let keyframes = plan.duckMusic && !plan.speech.isEmpty
            ? try duckingKeyframes(
                speech: plan.speech.map(\.destRange),
                total: plan.totalDuration
            )
            : []
        let clip = try Clip(
            assetID: musicID,
            sourceRange: range,
            destRange: range,
            audio: try ClipAudioSettings(
                gain: gain,
                volumeKeyframes: keyframes
            )
        )
        return try Track(kind: .audio, name: "A1 · 音乐", clips: [clip])
    }

    /// Lowers the music bed while narration plays and restores it in gaps.
    /// The keyframes are ordinary audio automation, so the user can edit them.
    static func duckingKeyframes(
        speech: [TimeRange],
        total: RationalTime
    ) throws -> [AudioKeyframe] {
        let totalSeconds = EditTime.seconds(total)
        guard totalSeconds > 0.2 else { return [] }
        var events: [(Double, Double)] = [(0, 1)]
        for range in speech.sorted(by: { $0.start < $1.start }) {
            let start = max(0, EditTime.seconds(range.start) - 0.15)
            let duckIn = EditTime.seconds(range.start) + 0.05
            let duckOut = max(duckIn + 0.05, EditTime.seconds(range.end) - 0.05)
            let release = EditTime.seconds(range.end) + 0.2
            events.append((start, 1))
            events.append((duckIn, 0.4))
            events.append((duckOut, 0.4))
            if release < totalSeconds {
                events.append((release, 1))
            }
        }
        var keyframes: [AudioKeyframe] = []
        var previous: RationalTime?
        for (time, gain) in events.sorted(by: { $0.0 < $1.0 }) {
            guard time >= 0, time < totalSeconds,
                  let moment = EditTime.time(
                      seconds: time,
                      denominator: 1000
                  ),
                  previous.map({ moment > $0 }) ?? true
            else {
                continue
            }
            keyframes.append(
                try AudioKeyframe(time: moment, gain: gain)
            )
            previous = moment
        }
        return keyframes
    }

    static func animation(
        for clip: TemplateClip
    ) throws -> ClipAnimation? {
        let duration = clip.destRange.duration
        guard duration > .zero,
              EditTime.seconds(duration) > 0.15,
              clip.motion != .none else {
            return nil
        }
        return try animation(
            tracks: motionTracks(for: clip),
            duration: duration
        )
    }

    static func motionTracks(
        for clip: TemplateClip
    ) -> [(ClipTransformProperty, [(Double, Double)])] {
        let base = clip.baseScale
        switch clip.motion {
        case .none:
            return []
        case .pushIn:
            return [(.scale, [(0, base), (1, base * 1.08)])]
        case .pullOut:
            return [(.scale, [(0, base * 1.08), (1, base)])]
        case .panLeft:
            return [(.positionX, [(0, 0.03), (1, -0.03)])]
        case .panRight:
            return [(.positionX, [(0, -0.03), (1, 0.03)])]
        case .kenBurns:
            return [
                (.scale, [(0, base * 1.02), (1, base * 1.09)]),
                (.positionY, [(0, 0.012), (1, -0.012)])
            ]
        }
    }

    static func textAnimation(
        for text: TemplateTextClip
    ) throws -> ClipAnimation? {
        let duration = text.destRange.duration
        let seconds = EditTime.seconds(duration)
        guard text.entrance != .none, seconds > 0.1 else { return nil }
        // A very short subtitle piece can be shorter than the nominal 0.18s
        // fade-in. Clamp to the clip duration so animation keyframes never
        // exceed the clip and crash the whole compile.
        let nominalSeconds = min(0.55, max(0.18, seconds * 0.4))
        guard let nominal = EditTime.time(seconds: nominalSeconds) else {
            return nil
        }
        let enterTime = min(nominal, duration)
        _ = duration
        var tracks: [(ClipTransformProperty, [(Double, Double)])] = []
        switch text.entrance {
        case .none:
            return nil
        case .fade:
            tracks.append((.opacity, [(0, 0), (1, 1)]))
        case .slideUp:
            let baseY = text.style?.positionY ?? text.positionY
            tracks.append(
                (.positionY, [(0, baseY + 0.09), (1, baseY)])
            )
            tracks.append((.opacity, [(0, 0), (1, 1)]))
        case .slideLeft:
            tracks.append((.positionX, [(0, 0.18), (1, 0)]))
            tracks.append((.opacity, [(0, 0), (1, 1)]))
        case .typewriter:
            tracks.append((.opacity, [(0, 0), (1, 1)]))
        }
        return try animation(
            tracks: tracks,
            duration: enterTime
        )
    }

    static func animation(
        tracks: [(ClipTransformProperty, [(Double, Double)])],
        duration: RationalTime
    ) throws -> ClipAnimation? {
        var transformTracks: [TransformTrack] = []
        for (property, values) in tracks {
            var keyframes: [TransformKeyframe] = []
            for (fraction, value) in values {
                let time: RationalTime
                if fraction <= 0 {
                    time = .zero
                } else if fraction >= 1 {
                    // Use the exact clip/enter duration for the final keyframe:
                    // a Double round-trip can land one tick beyond the clip.
                    time = duration
                } else {
                    guard let scaled = EditTime.time(
                        seconds: EditTime.seconds(duration) * fraction
                    ) else {
                        return nil
                    }
                    time = scaled
                }
                keyframes.append(
                    try TransformKeyframe(
                        time: time,
                        value: value,
                        easing: fraction == 0 ? .easeInOut : .linear
                    )
                )
            }
            transformTracks.append(
                try TransformTrack(property: property, keyframes: keyframes)
            )
        }
        return try ClipAnimation(tracks: transformTracks)
    }
}
