import Foundation

extension Clip {
    static func validateTiming(
        sourceRange: TimeRange,
        destRange: TimeRange,
        speed: ClipSpeed
    ) throws(TimelineModelError) {
        guard sourceRange.duration > .zero else {
            throw .emptySourceRange
        }
        let expectedDuration = try speed.destinationDuration(
            forSource: sourceRange.duration
        )
        guard destRange.duration == expectedDuration else {
            throw .clipDurationMismatch
        }
    }

    static func validateSource(
        sourceKind: ClipSourceKind,
        text: ClipText?,
        speed: ClipSpeed
    ) throws(TimelineModelError) {
        switch sourceKind {
        case .video:
            guard text == nil else {
                throw .invalidText
            }
        case .image:
            guard text == nil else {
                throw .invalidText
            }
            guard speed.isNormal else {
                throw .invalidSpeed
            }
        case .text:
            guard text != nil else {
                throw .invalidText
            }
            guard speed.isNormal else {
                throw .invalidSpeed
            }
        }
    }

    static func validateEffects(
        transform: ClipTransform,
        animation: ClipAnimation?,
        audio: ClipAudioSettings,
        masks: [ClipMask],
        duration: RationalTime
    ) throws(TimelineModelError) {
        guard transform.isValid else {
            throw .invalidTransform
        }
        guard animation?.isValid(for: duration) ?? true else {
            throw .invalidAnimation
        }
        guard audio.isValid(for: duration) else {
            throw .invalidAudio
        }
        guard
            masks.count <= 16,
            Set(masks.map(\.id)).count == masks.count
        else {
            throw .invalidMask
        }
    }
}
