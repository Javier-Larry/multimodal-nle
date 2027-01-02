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
        nestedSequenceID: SequenceID?
    ) throws(TimelineModelError) {
        switch sourceKind {
        case .video, .image:
            guard text == nil else {
                throw .invalidText
            }
            guard nestedSequenceID == nil else {
                throw .invalidNestedSequence
            }
        case .text:
            guard text != nil else {
                throw .invalidText
            }
            guard nestedSequenceID == nil else {
                throw .invalidNestedSequence
            }
        case .sequence:
            guard text == nil else {
                throw .invalidText
            }
            guard nestedSequenceID != nil else {
                throw .invalidNestedSequence
            }
        }
    }

    /// A nested clip is a placement handle, not a compositing node yet. Its
    /// render fields stay at defaults so no edit is silently ignored; the
    /// child sequence owns transforms, grades, and transitions.
    struct NestedFields {
        let speed: ClipSpeed
        let transform: ClipTransform
        let blendMode: ClipBlendMode
        let transitionOut: Transition?
        let animation: ClipAnimation?
        let audio: ClipAudioSettings
        let color: ClipColorGrade
        let lut: ClipLUT?
        let chromaKey: ClipChromaKey?
        let secondaryGrade: ClipSecondaryGrade?
        let masks: [ClipMask]
        let effects: [ClipEffect]

        var isRenderableByPlacement: Bool {
            speed.isNormal
                && transform.isIdentity
                && blendMode == .normal
                && transitionOut == nil
                && animation == nil
                && audio.isUnity
                && color.isIdentity
                && lut == nil
                && chromaKey == nil
                && secondaryGrade == nil
                && masks.isEmpty
                && effects.isEmpty
        }
    }

    static func validateSourceFields(
        sourceKind: ClipSourceKind,
        text: ClipText?,
        nestedSequenceID: SequenceID?,
        nested: NestedFields
    ) throws(TimelineModelError) {
        try validateSource(
            sourceKind: sourceKind,
            text: text,
            nestedSequenceID: nestedSequenceID
        )
        if sourceKind == .sequence {
            try validateNested(nested)
        }
    }

    static func validateNested(
        _ fields: NestedFields
    ) throws(TimelineModelError) {
        guard fields.isRenderableByPlacement else {
            throw .invalidNestedSequence
        }
    }

    // swiftlint:disable:next function_parameter_count
    static func validateEffects(
        transform: ClipTransform,
        animation: ClipAnimation?,
        audio: ClipAudioSettings,
        masks: [ClipMask],
        effects: [ClipEffect],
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
        guard
            effects.count <= 16,
            effects.allSatisfy(\.isValid)
        else {
            throw .invalidEffect
        }
    }
}
