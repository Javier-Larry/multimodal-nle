import Foundation
import TimelineCore

extension TimelineDemoModel {
    private enum SpeedRampError: Error {
        case unsupportedClip
        case pieceMismatch
    }

    /// Replaces the selected clip with a linear speed ramp. The destination
    /// window is unchanged, so later clips never move; each piece is an ordinary
    /// clip the user can edit or delete.
    public func applySpeedRamp(
        startMultiplier: Double,
        endMultiplier: Double,
        steps: Int = 8
    ) {
        let multipliers = (0..<max(2, steps)).map { index in
            startMultiplier
                + (endMultiplier - startMultiplier)
                    * ((Double(index) + 0.5) / Double(max(2, steps)))
        }
        applySpeedCurve(multipliers)
    }

    /// Applies an arbitrary speed curve (up to 32 sampled multipliers).
    public func applySpeedCurve(_ multipliers: [Double]) {
        guard let clip = selectedClip,
              clip.sourceKind == .video,
              let track = tracks.first(where: {
                  $0.clips.contains { $0.id == clip.id }
              }),
              !track.isLocked else {
            fail("先在时间轴上选一个视频片段。")
            return
        }
        let pieces = SpeedRampPlanner.pieces(
            source: clip.sourceRange,
            destination: clip.destRange,
            multipliers: multipliers
        )
        guard pieces.count >= 2 else {
            fail("片段太短，做不了速度渐变。")
            return
        }
        let boundaries = pieces.dropLast().map(\.destRange.end)
        _ = commit(
            { project in
                var updated = project
                for boundary in boundaries.reversed() {
                    updated = try updated.splittingClip(
                        clip.id,
                        at: boundary
                    )
                }
                return try Self.replacingSpeedRamp(
                    updated,
                    context: RampContext(
                        sequenceID: self.sequenceID,
                        trackID: track.id,
                        sourceRange: clip.destRange,
                        pieces: pieces
                    )
                )
            },
            success: "已应用速度渐变（\(pieces.count) 段，时长不变）。"
        )
    }

    private struct RampContext {
        let sequenceID: SequenceID
        let trackID: TrackID
        let sourceRange: TimeRange
        let pieces: [SpeedRampPiece]
    }

    private static func replacingSpeedRamp(
        _ project: Project,
        context: RampContext
    ) throws -> Project {
        guard let sequence = project.sequences.first(
            where: { $0.id == context.sequenceID }
        ), let track = sequence.tracks.first(
            where: { $0.id == context.trackID }
        ) else {
            throw TimelineEditError.sequenceNotFound(context.sequenceID)
        }
        let split = track.clips
            .filter {
                $0.destRange.start >= context.sourceRange.start
                    && $0.destRange.end <= context.sourceRange.end
            }
            .sorted { $0.destRange.start < $1.destRange.start }
        guard split.count == context.pieces.count else {
            throw SpeedRampError.pieceMismatch
        }
        let replacements = try replacementClips(
            split: split,
            pieces: context.pieces
        )
        let outside = track.clips.filter {
            $0.destRange.end <= context.sourceRange.start
                || $0.destRange.start >= context.sourceRange.end
        }
        let merged = (outside + replacements).sorted {
            $0.destRange.start < $1.destRange.start
        }
        return try replacing(
            track: track,
            with: merged,
            sequence: sequence,
            project: project
        )
    }

    private static func replacementClips(
        split: [Clip],
        pieces: [SpeedRampPiece]
    ) throws -> [Clip] {
        try zip(pieces, split).map { piece, splitClip in
            try Clip(
                id: splitClip.id,
                assetID: splitClip.assetID,
                sourceKind: splitClip.sourceKind,
                text: splitClip.text,
                nestedSequenceID: splitClip.nestedSequenceID,
                sourceRange: piece.sourceRange,
                destRange: splitClip.destRange,
                audioMode: splitClip.audioMode,
                speed: piece.speed,
                transform: splitClip.transform,
                blendMode: splitClip.blendMode,
                transitionOut: splitClip.transitionOut,
                animation: splitClip.animation,
                audio: splitClip.audio,
                color: splitClip.color,
                lut: splitClip.lut,
                chromaKey: splitClip.chromaKey,
                secondaryGrade: splitClip.secondaryGrade,
                masks: splitClip.masks
            )
        }
    }

    private static func replacing(
        track: Track,
        with clips: [Clip],
        sequence: Sequence,
        project: Project
    ) throws -> Project {
        let newTrack = try Track(
            id: track.id,
            kind: track.kind,
            name: track.name,
            isMuted: track.isMuted,
            isHidden: track.isHidden,
            isLocked: track.isLocked,
            clips: clips
        )
        let newSequence = try Sequence(
            id: sequence.id,
            name: sequence.name,
            frameRate: sequence.frameRate,
            tracks: sequence.tracks.map {
                $0.id == track.id ? newTrack : $0
            },
            markers: sequence.markers
        )
        return try Project(
            frameRate: project.frameRate,
            sequences: project.sequences.map {
                $0.id == sequence.id ? newSequence : $0
            }
        )
    }
}
