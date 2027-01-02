import Foundation

// swiftlint:disable file_length
extension Project {
    /// Changes a clip's playback rate while keeping its source media fixed.
    ///
    /// Keyframes and fades are remapped through media time so they stay on the
    /// same source frames. A faster clip becomes shorter; if the new end would
    /// overlap a neighbor or invalidate a transition, the edit is rejected.
    public func settingClipSpeed(
        _ clipID: ClipID,
        to speed: ClipSpeed
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            let newDuration = try speed.destinationDuration(
                forSource: clip.sourceRange.duration
            )
            let newDestRange = try TimeRange(
                start: clip.destRange.start,
                end: clip.destRange.start + newDuration
            )
            let mapTime: (RationalTime) throws -> RationalTime = { time in
                let sourceTime = try clip.speed.sourceDuration(forDestination: time)
                return try speed.destinationDuration(forSource: sourceTime)
            }
            return try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: newDestRange,
                audioMode: clip.audioMode,
                speed: speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: try clip.animation?.mappingTimes(mapTime),
                audio: try clip.audio.mappingTimes(mapTime),
                color: clip.color,
                lut: clip.lut,
                chromaKey: clip.chromaKey,
                secondaryGrade: clip.secondaryGrade,
                masks: try clip.masks.map { try $0.mappingTimes(mapTime) },
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipTransform(
        _ clipID: ClipID,
        transform: ClipTransform
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: transform,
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
    }

    public func settingClipAnimation(
        _ clipID: ClipID,
        animation: ClipAnimation?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: animation,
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
    }

    public func settingClipAudio(
        _ clipID: ClipID,
        audio: ClipAudioSettings
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: clip.animation,
                audio: audio,
                color: clip.color,
                lut: clip.lut,
                chromaKey: clip.chromaKey,
                secondaryGrade: clip.secondaryGrade,
                masks: clip.masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipColor(
        _ clipID: ClipID,
        color: ClipColorGrade
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: clip.animation,
                audio: clip.audio,
                color: color,
                lut: clip.lut,
                chromaKey: clip.chromaKey,
                secondaryGrade: clip.secondaryGrade,
                masks: clip.masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipLUT(
        _ clipID: ClipID,
        lut: ClipLUT?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: clip.animation,
                audio: clip.audio,
                color: clip.color,
                lut: lut,
                chromaKey: clip.chromaKey,
                secondaryGrade: clip.secondaryGrade,
                masks: clip.masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipChromaKey(
        _ clipID: ClipID,
        chromaKey: ClipChromaKey?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: clip.transitionOut,
                animation: clip.animation,
                audio: clip.audio,
                color: clip.color,
                lut: clip.lut,
                chromaKey: chromaKey,
                secondaryGrade: clip.secondaryGrade,
                masks: clip.masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    /// Sets or clears the HSL-qualified secondary grade. Passing nil returns
    /// the clip to a single primary grade.
    public func settingClipSecondaryGrade(
        _ clipID: ClipID,
        secondaryGrade: ClipSecondaryGrade?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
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
                secondaryGrade: secondaryGrade,
                masks: clip.masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipMasks(
        _ clipID: ClipID,
        masks: [ClipMask]
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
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
                masks: masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipText(
        _ clipID: ClipID,
        text: ClipText?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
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
    }

    public func settingClipAudioMode(
        _ clipID: ClipID,
        audioMode: ClipAudioMode
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: audioMode,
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
    }

    public func settingClipBlendMode(
        _ clipID: ClipID,
        blendMode: ClipBlendMode
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: blendMode,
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
    }

    public func settingClipTransition(
        _ clipID: ClipID,
        transition: Transition?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
                audioMode: clip.audioMode,
                speed: clip.speed,
                transform: clip.transform,
                blendMode: clip.blendMode,
                transitionOut: transition,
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
    }

    /// Replaces the keyframe animation of one mask on a clip. Passing an
    /// empty array returns the mask to its static polygon.
    public func settingClipMaskKeyframes(
        _ clipID: ClipID,
        maskID: MaskID,
        keyframes: [MaskKeyframe]
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            guard let index = clip.masks.firstIndex(where: { $0.id == maskID }) else {
                throw TimelineModelError.invalidMask
            }
            let mask = clip.masks[index]
            var masks = clip.masks
            masks[index] = try ClipMask(
                id: mask.id,
                points: mask.points,
                feather: mask.feather,
                isInverted: mask.isInverted,
                smoothing: mask.smoothing,
                keyframes: keyframes
            )
            return try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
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
                masks: masks,
                effects: clip.effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    public func settingClipEffects(
        _ clipID: ClipID,
        effects: [ClipEffect]
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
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
                effects: effects,
                linkGroupID: clip.linkGroupID
            )
        }
    }

    /// Assigns or clears the group that ties this clip to peers for agent
    /// link/sync edits. Peers keep their own membership; callers that sync a
    /// group of clips issue one edit per clip.
    public func settingClipLinkGroupID(
        _ clipID: ClipID,
        to linkGroupID: UUID?
    ) throws(TimelineEditError) -> Project {
        try replacingClip(clipID) { clip in
            try Clip(
                id: clip.id,
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: clip.destRange,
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
                linkGroupID: linkGroupID
            )
        }
    }

    private func replacingClip(
        _ clipID: ClipID,
        _ make: (Clip) throws -> Clip
    ) throws(TimelineEditError) -> Project {
        guard let location = clipLocation(for: clipID) else {
            throw .clipNotFound(clipID)
        }
        try ensureUnlocked(at: location)
        let current = clip(at: location)
        var clips = trackClips(at: location)

        let updated: Clip
        do {
            updated = try make(current)
        } catch {
            throw mapEditError(error)
        }
        clips[location.clipIndex] = updated
        return try replacingClips(clips, at: location)
    }
}

// swiftlint:enable file_length
