/// Errors raised when constructing or decoding the L1 model.
public enum TimelineModelError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case nonPositiveFrameRate
    case duplicateSequenceID(SequenceID)
    case duplicateTrackID(TrackID)
    case duplicateClipID(ClipID)
    case emptySourceRange
    case clipDurationMismatch
    case overlappingClips
    case duplicateMarkerID(MarkerID)
    case invalidTransform
    case invalidTransition
    case invalidSpeed
    case invalidAnimation
    case invalidAudio
    case invalidColor
    case invalidLUT
    case invalidChromaKey
    case invalidMask
    case invalidText
    case invalidEffect
    case invalidNestedSequence
    case nestedClipOnAudioTrack(ClipID)
    case invalidNestedTransition
    case sequenceReferenceMissing
    case nestedSequenceCycle
    case nestedSequenceTooDeep
    case nestedSequenceWindowOutOfRange
}
