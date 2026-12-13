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
        let clip = try Clip(
            assetID: musicID,
            sourceRange: range,
            destRange: range,
            audio: try ClipAudioSettings(
                gain: plan.template == .review ? 0.22 : 0.9
            )
        )
        return try Track(kind: .audio, name: "A1 · 音乐", clips: [clip])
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
        let enter = min(0.55, max(0.18, seconds * 0.4))
        guard let enterTime = EditTime.time(seconds: enter) else {
            return nil
        }
        _ = duration
        var tracks: [(ClipTransformProperty, [(Double, Double)])] = []
        switch text.entrance {
        case .none:
            return nil
        case .fade:
            tracks.append((.opacity, [(0, 0), (1, 1)]))
        case .slideUp:
            tracks.append(
                (.positionY, [(0, text.positionY + 0.09), (1, text.positionY)])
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
                guard let time = EditTime.time(
                    seconds: EditTime.seconds(duration) * fraction
                ) else {
                    return nil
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
