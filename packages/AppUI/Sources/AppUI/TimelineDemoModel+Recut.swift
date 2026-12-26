import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// True when the selected clip is a visual layer that can be replaced
    /// without touching narration.
    public var canRecutSelectedSegment: Bool {
        guard let clip = selectedClip,
              let track = track(of: clip) else {
            return false
        }
        return track.kind == .video
            && !track.name.contains("口播")
            && (clip.sourceKind == .video || clip.sourceKind == .image)
    }

    /// Re-picks the source shot for the selected segment while keeping its
    /// destination window and effects. This is a deterministic swap of the
    /// same media kind, so it is fast and always undoable.
    @discardableResult
    public func recutSelectedSegment() -> Bool {
        guard let (clip, track) = recutTarget() else { return false }
        let alternatives = recutAlternatives(for: clip)
        guard !alternatives.isEmpty else {
            fail("没有别的同类素材可以换。")
            return false
        }
        let currentName = assetURLs[clip.assetID]?.lastPathComponent ?? ""
        let index = alternatives.firstIndex { $0.name == currentName } ?? -1
        let next = alternatives[(index + 1) % alternatives.count]
        do {
            let newClip = try recutClip(clip, to: next.id)
            return commit(
                { project in
                    try Self.replacing(
                        clip: newClip,
                        in: track,
                        project: project,
                        sequenceID: self.sequenceID
                    )
                },
                success: "已把这一段换成「\(next.name)」，其余时间不变。"
            )
        } catch {
            fail("换镜头失败：\(error)")
            return false
        }
    }

    public func recutSelectedSegmentFromAssistant() {
        guard canRecutSelectedSegment else {
            appendAssistantMessage(
                .assistant,
                "先在时间轴上选一个 B-roll 或画面片段，我再换这一段。"
            )
            return
        }
        _ = recutSelectedSegment()
        appendAssistantMessage(.assistant, statusMessage)
    }

    private func recutTarget() -> (Clip, Track)? {
        guard let clip = selectedClip,
              let track = track(of: clip) else {
            fail("先在时间轴上选一个 B-roll 或画面片段。")
            return nil
        }
        guard canRecutSelectedSegment else {
            if track.name.contains("口播") {
                fail("这是口播轨，换镜头会丢失口播；请选 B-roll 或画面轨。")
            } else {
                fail("这个片段不能换镜头。")
            }
            return nil
        }
        return (clip, track)
    }

    private func track(of clip: Clip) -> Track? {
        tracks.first { $0.clips.contains { $0.id == clip.id } }
    }

    private func recutAlternatives(
        for clip: Clip
    ) -> [(id: AssetID, name: String)] {
        assetURLs.compactMap { assetID, url in
            guard assetID != clip.assetID,
                  (assetKinds[assetID] ?? .video) == clip.sourceKind,
                  clip.sourceKind == .image
                    || (assetDurations[assetID] ?? .zero)
                        >= clip.destRange.duration
            else {
                return nil
            }
            return (assetID, url.lastPathComponent)
        }
        .sorted { $0.name < $1.name }
    }

    private func recutClip(
        _ clip: Clip,
        to assetID: AssetID
    ) throws -> Clip {
        try Clip(
            id: clip.id,
            assetID: assetID,
            sourceKind: clip.sourceKind,
            sourceRange: try TimeRange(
                start: .zero,
                end: clip.destRange.duration
            ),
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
            masks: clip.masks
        )
    }

    private static func replacing(
        clip: Clip,
        in track: Track,
        project: Project,
        sequenceID: SequenceID
    ) throws -> Project {
        let newTrack = try Track(
            id: track.id,
            kind: track.kind,
            name: track.name,
            isMuted: track.isMuted,
            isHidden: track.isHidden,
            isLocked: track.isLocked,
            clips: track.clips.map { $0.id == clip.id ? clip : $0 }
        )
        guard let sequence = project.sequences.first(
            where: { $0.id == sequenceID }
        ) else {
            throw TimelineEditError.sequenceNotFound(sequenceID)
        }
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
                $0.id == sequenceID ? newSequence : $0
            }
        )
    }
}
