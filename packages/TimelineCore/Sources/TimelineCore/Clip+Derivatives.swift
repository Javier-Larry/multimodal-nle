import Foundation

func shifted(_ clip: Clip, by delta: RationalTime) throws -> Clip {
    try Clip(
        id: clip.id,
        assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
        sourceRange: clip.sourceRange,
        destRange: TimeRange(
            start: clip.destRange.start + delta,
            end: clip.destRange.end + delta
        ),
        audioMode: clip.audioMode,
        speed: clip.speed,
        transform: clip.transform,
        blendMode: clip.blendMode,
        transitionOut: clip.transitionOut,
        animation: clip.animation,
        audio: clip.audio,
        color: clip.color,
        lut: clip.lut,
        chromaKey: clip.chromaKey,
        secondaryGrade: clip.secondaryGrade,
        masks: clip.masks,
        effects: clip.effects,
        linkGroupID: clip.linkGroupID
    )
}

func leftRemainder(of clip: Clip, endingAt end: RationalTime) throws -> Clip {
    let offset = try end - clip.destRange.start
    let sourceEnd = try clip.sourceRange.start
        + clip.speed.sourceDuration(forDestination: offset)
    let window = try TimeRange(start: .zero, end: offset)
    return try Clip(
        id: clip.id,
        assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
        sourceRange: TimeRange(start: clip.sourceRange.start, end: sourceEnd),
        destRange: TimeRange(start: clip.destRange.start, end: end),
        audioMode: clip.audioMode,
        speed: clip.speed,
        transform: clip.transform,
        blendMode: clip.blendMode,
        animation: try clip.animation?.windowed(window),
        audio: try clip.audio.windowed(window, oldDuration: clip.destRange.duration),
        color: clip.color,
        lut: clip.lut,
        chromaKey: clip.chromaKey,
        secondaryGrade: clip.secondaryGrade,
        masks: try clip.masks.map { try $0.windowed(window, oldDuration: clip.destRange.duration) },
        effects: clip.effects,
        linkGroupID: clip.linkGroupID
    )
}

func rightRemainder(
    of clip: Clip,
    startingAt start: RationalTime,
    id: ClipID
) throws -> Clip {
    let offset = try start - clip.destRange.start
    let sourceStart = try clip.sourceRange.start
        + clip.speed.sourceDuration(forDestination: offset)
    let window = try TimeRange(start: offset, end: clip.destRange.duration)
    return try Clip(
        id: id,
        assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
        sourceRange: TimeRange(start: sourceStart, end: clip.sourceRange.end),
        destRange: TimeRange(start: start, end: clip.destRange.end),
        audioMode: clip.audioMode,
        speed: clip.speed,
        transform: clip.transform,
        blendMode: clip.blendMode,
        transitionOut: clip.transitionOut,
        animation: try clip.animation?.windowed(window),
        audio: try clip.audio.windowed(window, oldDuration: clip.destRange.duration),
        color: clip.color,
        lut: clip.lut,
        chromaKey: clip.chromaKey,
        secondaryGrade: clip.secondaryGrade,
        masks: try clip.masks.map { try $0.windowed(window, oldDuration: clip.destRange.duration) },
        effects: clip.effects,
        linkGroupID: clip.linkGroupID
    )
}

extension Project {
    /// Adds a whole sequence to the project. The caller keeps the returned
    /// project; a sequence is never created implicitly.
    public func addingSequence(_ sequence: Sequence) throws(TimelineEditError) -> Project {
        do {
            return try Project(
                schemaVersion: schemaVersion,
                frameRate: frameRate,
                sequences: sequences + [sequence]
            )
        } catch {
            throw mapEditError(error)
        }
    }
}
