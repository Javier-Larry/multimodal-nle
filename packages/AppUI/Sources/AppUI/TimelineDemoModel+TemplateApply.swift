import Foundation
import TimelineCore

extension TimelineDemoModel {
    /// Appends the generated template cut after the current sequence's last
    /// clip. Generated tracks are added on top of the existing video tracks so
    /// new text/B-roll stays visible; existing timing is never rewritten.
    @discardableResult
    public func appendTemplateCandidateToCurrentTimeline() -> Bool {
        guard let candidate = templateCandidate else {
            fail("没有可追加的模板候选。")
            return false
        }
        let appended = appendGenerated(
            sequence: candidate.sequence,
            assets: candidate.assets,
            durations: candidate.durations,
            label: candidate.plan.title
        )
        if appended {
            templateCandidate = nil
        }
        return appended
    }

    @discardableResult
    public func appendThemeCandidateToCurrentTimeline() -> Bool {
        guard let candidate = themeCandidate else {
            fail("没有可追加的主题成片候选。")
            return false
        }
        let appended = appendGenerated(
            sequence: candidate.sequence,
            assets: candidate.assets,
            durations: candidate.durations,
            label: candidate.title
        )
        if appended {
            themeCandidate = nil
        }
        return appended
    }

    @discardableResult
    public func appendAssistantCandidateToCurrentTimeline() -> Bool {
        guard let candidate = assistantCandidate else {
            fail("没有可追加的 AI 候选。")
            return false
        }
        let appended = appendGenerated(
            sequence: candidate.sequence,
            assets: candidate.assets,
            durations: candidate.durations,
            label: candidate.plan.name
        )
        if appended {
            assistantCandidate = nil
        }
        return appended
    }

    private func appendGenerated(
        sequence: Sequence,
        assets: [AssetID: URL],
        durations: [AssetID: RationalTime],
        label: String
    ) -> Bool {
        guard let current = currentSequence else {
            fail("当前没有可追加的时间线。")
            return false
        }
        do {
            let merged = try Self.appending(sequence, to: current)
            let snapshot = Snapshot(
                project: project,
                selectedClipID: selectedClipID
            )
            project = try Self.replacing(merged, in: project)
            mergeAssets(assets, durations: durations, sequence: sequence)
            undoStack.append(snapshot)
            redoStack.removeAll()
            syncHistoryAvailability()
            syncTimelineDuration()
            rebuildPreview()
            selectedClipID = merged.tracks.flatMap(\.clips).last?.id
            succeed("已把「\(label)」追加到当前时间线。")
            return true
        } catch {
            fail("追加 AI 剪辑失败：\(error)")
            return false
        }
    }

    private func mergeAssets(
        _ assets: [AssetID: URL],
        durations: [AssetID: RationalTime],
        sequence: Sequence
    ) {
        for (assetID, url) in assets {
            assetURLs[assetID] = url
        }
        for (assetID, duration) in durations {
            assetDurations[assetID] = duration
        }
        for clip in sequence.tracks.flatMap(\.clips) {
            switch clip.sourceKind {
            case .image:
                assetKinds[clip.assetID] = .image
            case .video:
                assetKinds[clip.assetID] = assetKinds[clip.assetID] ?? .video
            case .text, .sequence:
                break
            }
        }
    }

    private static func appending(
        _ generated: Sequence,
        to current: Sequence
    ) throws -> Sequence {
        let offset = current.duration
        let videoTracks = try generated.tracks
            .filter { $0.kind == .video }
            .map { try shifted($0, by: offset) }
        let audioTracks = try generated.tracks
            .filter { $0.kind == .audio }
            .map { try shifted($0, by: offset) }
        let markers = try generated.markers.map { marker in
            Marker(
                time: try marker.time + offset,
                name: "AI · \(marker.name)"
            )
        }
        return try Sequence(
            id: current.id,
            name: current.name,
            frameRate: current.frameRate,
            tracks: videoTracks + current.tracks + audioTracks,
            markers: current.markers + markers
        )
    }

    private static func shifted(
        _ track: Track,
        by offset: RationalTime
    ) throws -> Track {
        let clips = try track.clips.map { clip in
            let start = try clip.destRange.start + offset
            let end = try clip.destRange.end + offset
            return try Clip(
                assetID: clip.assetID,
                sourceKind: clip.sourceKind,
                text: clip.text,
                nestedSequenceID: clip.nestedSequenceID,
                sourceRange: clip.sourceRange,
                destRange: try TimeRange(start: start, end: end),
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
        return try Track(
            kind: track.kind,
            name: "AI · \(track.name)",
            clips: clips
        )
    }

    private static func replacing(
        _ sequence: Sequence,
        in project: Project
    ) throws -> Project {
        try Project(
            frameRate: project.frameRate,
            sequences: project.sequences.map {
                $0.id == sequence.id ? sequence : $0
            }
        )
    }
}
