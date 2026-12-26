import Foundation
import TimelineCore

public struct SubtitleEntry: Hashable, Sendable {
    public let startSeconds: Double
    public let endSeconds: Double
    public let text: String

    public init(startSeconds: Double, endSeconds: Double, text: String) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.text = text
    }
}

/// Exports text clips on a sequence as SRT or WebVTT subtitles.
///
/// Text layers are ordinary timeline clips, so their destination ranges are
/// the subtitle timings. Non-text clips are ignored and entries are sorted by
/// start time; no separate subtitle store is introduced.
public enum SubtitleExporter {
    public static func entries(
        project: Project,
        sequenceID: SequenceID? = nil
    ) throws -> [SubtitleEntry] {
        let sequence: Sequence
        if let sequenceID {
            guard let found = project.sequences.first(where: { $0.id == sequenceID }) else {
                throw OTIOError.sequenceNotFound
            }
            sequence = found
        } else {
            guard let first = project.sequences.first else {
                throw OTIOError.sequenceNotFound
            }
            sequence = first
        }
        var entries: [SubtitleEntry] = []
        for clip in sequence.tracks.flatMap(\.clips) where clip.sourceKind == .text {
            guard let text = clip.text else { continue }
            let start = seconds(clip.destRange.start)
            let end = seconds(clip.destRange.end)
            guard end > start else { continue }
            entries.append(
                SubtitleEntry(
                    startSeconds: start,
                    endSeconds: end,
                    text: text.content.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
        }
        entries.sort { lhs, rhs in
            if lhs.startSeconds != rhs.startSeconds {
                return lhs.startSeconds < rhs.startSeconds
            }
            return lhs.endSeconds < rhs.endSeconds
        }
        return entries
    }

    public static func srt(
        project: Project,
        sequenceID: SequenceID? = nil
    ) throws -> String {
        let entries = try entries(project: project, sequenceID: sequenceID)
        return entries.enumerated().map { index, entry in
            "\(index + 1)\n"
                + "\(timestamp(entry.startSeconds, separator: ",")) --> "
                + "\(timestamp(entry.endSeconds, separator: ","))\n"
                + "\(entry.text)\n"
        }.joined(separator: "\n")
    }

    public static func vtt(
        project: Project,
        sequenceID: SequenceID? = nil
    ) throws -> String {
        let entries = try entries(project: project, sequenceID: sequenceID)
        let body = entries.map { entry in
            "\(timestamp(entry.startSeconds, separator: ".")) --> "
                + "\(timestamp(entry.endSeconds, separator: "."))\n"
                + "\(entry.text)\n"
        }.joined(separator: "\n")
        return "WEBVTT\n\n" + body
    }

    static func timestamp(_ seconds: Double, separator: String) -> String {
        let totalMillis = max(0, Int((seconds * 1000).rounded()))
        let milliseconds = totalMillis % 1000
        let totalSeconds = totalMillis / 1000
        let secs = totalSeconds % 60
        let minutes = (totalSeconds / 60) % 60
        let hours = totalSeconds / 3600
        return String(
            format: "%02d:%02d:%02d%@%03d",
            hours, minutes, secs, separator, milliseconds
        )
    }

    private static func seconds(_ time: RationalTime) -> Double {
        Double(time.num) / Double(time.den)
    }
}
