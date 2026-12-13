import EditTools
import Foundation
import TimelineCore

/// Stable, human-readable names for everything a model may refer to.
///
/// Models are unreliable at copying UUIDs and cannot do frame arithmetic, so
/// the prompt shows a cue sheet and the harness rewrites cues into canonical
/// tool arguments before `ToolInvocation` decodes them. The tool contract in
/// `docs/spec/agent-tools.yaml` does not change: a cue is a harness-level
/// shorthand, not a new argument type.
public struct CueSheet: Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case asset
        case clip
        case shot
        case track
        case sequence
    }

    public struct Entry: Codable, Hashable, Sendable {
        public let cue: String
        public let kind: Kind
        public let identifier: String
        public let label: String
        public let startSeconds: Double?
        public let endSeconds: Double?

        public init(
            cue: String,
            kind: Kind,
            identifier: String,
            label: String,
            startSeconds: Double? = nil,
            endSeconds: Double? = nil
        ) {
            self.cue = cue
            self.kind = kind
            self.identifier = identifier
            self.label = label
            self.startSeconds = startSeconds
            self.endSeconds = endSeconds
        }
    }

    public let entries: [String: Entry]
    public let sequenceID: SequenceID
    public let frameRate: RationalTime

    public init(entries: [String: Entry], sequenceID: SequenceID, frameRate: RationalTime) {
        self.entries = entries
        self.sequenceID = sequenceID
        self.frameRate = frameRate
    }

    /// Builds the sheet from the project state at the start of one turn.
    public static func make(
        project: Project,
        sequenceID: SequenceID,
        assets: [(id: AssetID, label: String)],
        frameRate: RationalTime
    ) -> CueSheet {
        var entries: [String: Entry] = [
            "seq": Entry(
                cue: "seq",
                kind: .sequence,
                identifier: sequenceID.description,
                label: "current sequence"
            )
        ]
        addAssets(assets, to: &entries)
        guard let sequence = project.sequences.first(where: { $0.id == sequenceID }) else {
            return CueSheet(entries: entries, sequenceID: sequenceID, frameRate: frameRate)
        }
        addTracks(sequence.tracks, to: &entries)
        if let primary = sequence.tracks.first(where: { $0.kind == .video }) {
            addShots(primary.clips, to: &entries)
        }
        return CueSheet(entries: entries, sequenceID: sequenceID, frameRate: frameRate)
    }

    private static func addAssets(
        _ assets: [(id: AssetID, label: String)],
        to entries: inout [String: Entry]
    ) {
        for (index, asset) in assets.enumerated() {
            let cue = "a\(index + 1)"
            entries[cue] = Entry(
                cue: cue,
                kind: .asset,
                identifier: asset.id.description,
                label: asset.label
            )
        }
    }

    private static func addTracks(
        _ tracks: [Track],
        to entries: inout [String: Entry]
    ) {
        var videoIndex = 0
        var audioIndex = 0
        var clipIndex = 0
        for track in tracks {
            let cue: String
            if track.kind == .video {
                videoIndex += 1
                cue = "v\(videoIndex)"
            } else {
                audioIndex += 1
                cue = "au\(audioIndex)"
            }
            entries[cue] = Entry(
                cue: cue,
                kind: .track,
                identifier: track.id.description,
                label: track.name
            )
            let ordered = track.clips.sorted { $0.destRange.start < $1.destRange.start }
            for clip in ordered {
                clipIndex += 1
                let clipCue = "c\(clipIndex)"
                entries[clipCue] = Entry(
                    cue: clipCue,
                    kind: .clip,
                    identifier: clip.id.description,
                    label: "clip on \(cue)",
                    startSeconds: EditTime.seconds(clip.destRange.start),
                    endSeconds: EditTime.seconds(clip.destRange.end)
                )
            }
        }
    }

    private static func addShots(
        _ clips: [Clip],
        to entries: inout [String: Entry]
    ) {
        let shots = clips.sorted { $0.destRange.start < $1.destRange.start }
        for (index, clip) in shots.enumerated() {
            let cue = "s\(index + 1)"
            entries[cue] = Entry(
                cue: cue,
                kind: .shot,
                identifier: clip.id.description,
                label: "shot \(index + 1)",
                startSeconds: EditTime.seconds(clip.destRange.start),
                endSeconds: EditTime.seconds(clip.destRange.end)
            )
        }
    }

    /// Prompt text, grouped so the model sees assets, tracks, and cuts.
    public var promptDescription: String {
        let assets = sorted(.asset)
        let tracks = sorted(.track)
        let clips = sorted(.clip)
        let shots = sorted(.shot)
        var lines = [
            "Cues (prefer these over UUIDs; a cue used as a time means its start):",
            "- seq: current sequence"
        ]
        lines += assets.map { entry in
            "- \(entry.cue): asset \(entry.label)"
        }
        lines += tracks.map { entry in
            "- \(entry.cue): \(entry.label)"
        }
        lines += clips.map { entry in
            "- \(entry.cue): \(entry.label) \(rangeText(entry))"
        }
        lines += shots.map { entry in
            "- \(entry.cue): \(entry.label) \(rangeText(entry))"
        }
        if shots.count > 1 {
            lines.append(
                "- A cue in a time argument is its start; add \"edge\":\"end\" for its end."
            )
        }
        return lines.joined(separator: "\n")
    }

    private func sorted(_ kind: Kind) -> [Entry] {
        entries.values
            .filter { $0.kind == kind }
            .sorted { cueOrder($0.cue) < cueOrder($1.cue) }
    }

    private func cueOrder(_ cue: String) -> Int {
        Int(cue.drop(while: { !$0.isNumber })) ?? 0
    }

    private func rangeText(_ entry: Entry) -> String {
        guard let start = entry.startSeconds, let end = entry.endSeconds else {
            return ""
        }
        return String(format: "%.2f–%.2fs", start, end)
    }
}
