import EditTools
import Foundation
import TimelineCore

/// Turns a timeline transcript into caption lines, `insert_text_clip` calls and
/// clips. Line splitting is word-accurate (clip/segment boundaries, silences,
/// punctuation, `maxCharacters`, `maxDurationSeconds`); only a single overlong
/// word goes through `SubtitleBuilder.chunks`, which owns character breaking.
public enum TranscriptCaptionPlanner { // swiftlint:disable:this type_body_length
    // MARK: - Captions

    public static func captions(
        for transcript: TimelineTranscript,
        options: TranscriptCaptionOptions = .default,
        style: TranscriptCaptionStyle = .default
    ) -> [TranscriptCaption] {
        let resolvedStyle = style.resolvedSubtitle
        let words = transcript.words.sorted { lhs, rhs in
            if lhs.destinationStart != rhs.destinationStart {
                return lhs.destinationStart < rhs.destinationStart
            }
            return lhs.id < rhs.id
        }
        var groups: [[TimelineWord]] = []
        var current: [TimelineWord] = []
        for word in words {
            if let last = current.last,
               shouldBreak(after: last, next: word, current: current, options: options) {
                groups.append(current)
                current = []
            }
            current.append(word)
        }
        if !current.isEmpty {
            groups.append(current)
        }
        var result: [TranscriptCaption] = []
        for group in groups {
            appendCaptions(
                for: group,
                options: options,
                style: style,
                resolvedStyle: resolvedStyle,
                into: &result
            )
        }
        return result
    }

    /// Splits one (edited) caption line with the same limits and window.
    public static func splitCaption(
        _ caption: TranscriptCaption,
        options: TranscriptCaptionOptions = .default
    ) -> [TranscriptCaption] {
        let pieces = SubtitleBuilder.chunks(
            caption.text,
            maxCharacters: options.maxCharacters
        )
        guard pieces.count > 1 else { return pieces.isEmpty ? [] : [caption] }
        let startSeconds = EditTime.seconds(caption.destinationRange.start)
        let endSeconds = EditTime.seconds(caption.destinationRange.end)
        let total = endSeconds - startSeconds
        guard total > 0 else { return [caption] }
        let weights = pieces.map { max(1, $0.count) }
        let weightSum = Double(weights.reduce(0, +))
        var cursor = startSeconds
        var result: [TranscriptCaption] = []
        for (index, piece) in pieces.enumerated() {
            let span = total * Double(weights[index]) / weightSum
            let end = index == pieces.count - 1 ? endSeconds : min(cursor + span, endSeconds)
            defer { cursor = end }
            guard
                let start = TranscriptTimeGrid.round(seconds: cursor, denominator: 1_000, rounding: .nearest),
                let finish = TranscriptTimeGrid.round(seconds: end, denominator: 1_000, rounding: .nearest),
                finish > start,
                let range = try? TimeRange(start: start, end: finish)
            else { continue }
            let pieceWords = caption.words.filter { word in
                let middle = (EditTime.seconds(word.destinationStart) + EditTime.seconds(word.destinationEnd)) / 2
                return middle >= cursor && middle < end
            }
            result.append(
                TranscriptCaption(
                    id: "\(caption.id)#\(index)",
                    text: piece,
                    destinationRange: range,
                    words: pieceWords.isEmpty ? caption.words : pieceWords,
                    positionY: caption.positionY,
                    style: caption.style
                )
            )
        }
        return result
    }

    // MARK: - Timeline clips and tracks

    /// Real text `Clip`s through `TemplateCompiler`'s text compiler (fade
    /// entrance, `ClipText` from the resolved style, placement from `positionY`).
    public static func clips(for captions: [TranscriptCaption]) throws -> [Clip] {
        try captions.map { caption in
            try TemplateCompiler.makeTextClip(
                content: caption.text,
                source: caption.templateTextClip,
                positionX: 0
            )
        }
    }

    /// One video track holding caption clips in destination order. Captions are
    /// split at clip boundaries and never overlap, so `Track` stays valid.
    public static func textTrack(
        for captions: [TranscriptCaption],
        name: String = "口播字幕"
    ) throws -> Track {
        let ordered = captions.sorted { $0.destinationRange.start < $1.destinationRange.start }
        return try Track(kind: .video, name: name, clips: try clips(for: ordered))
    }

    // MARK: - insert_text_clip arguments and calls

    /// Full caption look: omitted style fields would fall back to tool defaults.
    public static func textPatch(for caption: TranscriptCaption) -> TextPatch {
        let style = caption.style
        return TextPatch(
            content: caption.text,
            fontName: style.fontName,
            fontSize: style.fontSize,
            color: rgbPatch(style.color),
            alignment: style.alignment,
            strokeWidth: style.strokeWidth,
            strokeColor: rgbPatch(style.strokeColor),
            backgroundColor: style.backgroundColor.map(rgbPatch),
            backgroundOpacity: style.backgroundOpacity
        )
    }

    /// `insert_text_clip` arguments (start, duration, full style, optional id);
    /// placement is applied by the paired `set_clip_transform` helper below.
    public static func insertTextClipArguments(
        for caption: TranscriptCaption,
        sequenceID: SequenceID,
        trackID: TrackID,
        clipID: ClipID? = nil
    ) -> InsertTextClipArgs {
        InsertTextClipArgs(
            sequenceID: sequenceID,
            trackID: trackID,
            destination: caption.destinationRange.start,
            duration: caption.destinationRange.duration,
            text: textPatch(for: caption),
            clipID: clipID
        )
    }

    public static func setTransformArguments(
        clipID: ClipID,
        positionY: Double
    ) -> SetClipTransformArgs {
        SetClipTransformArgs(
            clipID: clipID,
            transform: TransformPatch(positionY: positionY)
        )
    }

    public static func insertTextClipInvocation(
        for caption: TranscriptCaption,
        sequenceID: SequenceID,
        trackID: TrackID,
        clipID: ClipID? = nil
    ) throws -> ToolInvocation {
        try ToolInvocation.make(
            tool: "insert_text_clip",
            arguments: try TranscriptToolJSON.arguments(
                insertTextClipArguments(
                    for: caption,
                    sequenceID: sequenceID,
                    trackID: trackID,
                    clipID: clipID
                )
            )
        )
    }

    public static func insertTextClipCallJSON(
        for caption: TranscriptCaption,
        sequenceID: SequenceID,
        trackID: TrackID,
        clipID: ClipID? = nil,
        expectedTimelineVersion: Int
    ) throws -> JSONValue {
        TranscriptToolJSON.call(
            tool: "insert_text_clip",
            arguments: try TranscriptToolJSON.arguments(
                insertTextClipArguments(
                    for: caption,
                    sequenceID: sequenceID,
                    trackID: trackID,
                    clipID: clipID
                )
            ),
            expectedTimelineVersion: expectedTimelineVersion
        )
    }

    /// Plan JSON inserting every caption, each with a fresh explicit `ClipID`
    /// followed by `set_clip_transform` placing it at its anchor.
    public static func insertTextClipPlanJSON(
        captions: [TranscriptCaption],
        sequenceID: SequenceID,
        trackID: TrackID,
        expectedTimelineVersion: Int,
        planID: UUID = UUID()
    ) throws -> JSONValue {
        var calls: [JSONValue] = []
        for caption in captions {
            let clipID = ClipID()
            let insertArgs = insertTextClipArguments(
                for: caption,
                sequenceID: sequenceID,
                trackID: trackID,
                clipID: clipID
            )
            calls.append(
                TranscriptToolJSON.call(
                    tool: "insert_text_clip",
                    arguments: try TranscriptToolJSON.arguments(insertArgs),
                    expectedTimelineVersion: expectedTimelineVersion
                )
            )
            let transformArgs = setTransformArguments(
                clipID: clipID,
                positionY: caption.positionY
            )
            calls.append(
                TranscriptToolJSON.call(
                    tool: "set_clip_transform",
                    arguments: try TranscriptToolJSON.arguments(transformArgs),
                    expectedTimelineVersion: expectedTimelineVersion
                )
            )
        }
        return TranscriptToolJSON.plan(
            calls: calls,
            expectedTimelineVersion: expectedTimelineVersion,
            planID: planID
        )
    }

    // MARK: - Line splitting

    private static func shouldBreak(
        after last: TimelineWord,
        next: TimelineWord,
        current: [TimelineWord],
        options: TranscriptCaptionOptions
    ) -> Bool {
        // Separate clips/segments are independent speech fragments; keeping
        // them on one caption would claim a continuity the edit removed.
        if last.clipID != next.clipID
            || last.segmentIndex != next.segmentIndex
            || last.assetID != next.assetID
            || last.trackID != next.trackID {
            return true
        }
        if let maxGap = options.maxWordGapSeconds, maxGap >= 0 {
            let gap = EditTime.seconds(next.destinationStart) - EditTime.seconds(last.destinationEnd)
            if gap > maxGap + 1e-9 {
                return true
            }
        }
        if options.breakAfterPunctuation,
           let ending = last.text.trimmingCharacters(in: .whitespacesAndNewlines).last,
           options.punctuation.contains(ending) {
            return true
        }
        let candidate = joinTexts(current.map(\.text) + [next.text])
        if candidate.count > options.maxCharacters {
            return true
        }
        if let maxDuration = options.maxDurationSeconds,
           maxDuration > 0,
           let first = current.first {
            let duration = EditTime.seconds(next.destinationEnd)
                - EditTime.seconds(first.destinationStart)
            if duration > maxDuration + 1e-9 {
                return true
            }
        }
        return false
    }

    // swiftlint:disable:next function_body_length
    private static func appendCaptions(
        for group: [TimelineWord],
        options: TranscriptCaptionOptions,
        style: TranscriptCaptionStyle,
        resolvedStyle: SubtitleStyle,
        into result: inout [TranscriptCaption]
    ) {
        guard let first = group.first, let last = group.last else { return }
        let text = joinTexts(group.map(\.text))
        guard !text.isEmpty else { return }
        let start = first.destinationStart
        let end = last.destinationEnd
        guard end > start else { return }
        if text.count <= options.maxCharacters {
            guard let range = try? TimeRange(start: start, end: end) else { return }
            result.append(
                makeCaption(
                    index: result.count,
                    text: text,
                    range: range,
                    words: group,
                    style: style,
                    resolvedStyle: resolvedStyle
                )
            )
            return
        }
        // Only a single overlong word reaches here; reuse the existing
        // character-level chunker and spread its destination window by length.
        let pieces = SubtitleBuilder.chunks(text, maxCharacters: options.maxCharacters)
        guard !pieces.isEmpty else { return }
        let startSeconds = EditTime.seconds(start)
        let endSeconds = EditTime.seconds(end)
        let total = endSeconds - startSeconds
        let weights = pieces.map { max(1, $0.count) }
        let weightSum = Double(weights.reduce(0, +))
        var cursor = startSeconds
        for (index, piece) in pieces.enumerated() {
            let span = total * Double(weights[index]) / weightSum
            let pieceEnd = index == pieces.count - 1 ? endSeconds : min(cursor + span, endSeconds)
            defer { cursor = pieceEnd }
            guard
                let pieceStart = TranscriptTimeGrid.round(seconds: cursor, denominator: 1_000, rounding: .nearest),
                let pieceFinish = TranscriptTimeGrid.round(seconds: pieceEnd, denominator: 1_000, rounding: .nearest),
                pieceFinish > pieceStart,
                let range = try? TimeRange(start: max(pieceStart, start), end: min(pieceFinish, end)),
                range.duration > .zero
            else { continue }
            let pieceWords = group.filter { word in
                word.destinationEnd > range.start && word.destinationStart < range.end
            }
            result.append(
                makeCaption(
                    index: result.count,
                    text: piece,
                    range: range,
                    words: pieceWords.isEmpty ? group : pieceWords,
                    style: style,
                    resolvedStyle: resolvedStyle
                )
            )
        }
    }

    // swiftlint:disable:next function_parameter_count
    private static func makeCaption(
        index: Int,
        text: String,
        range: TimeRange,
        words: [TimelineWord],
        style: TranscriptCaptionStyle,
        resolvedStyle: SubtitleStyle
    ) -> TranscriptCaption {
        TranscriptCaption(
            id: "caption#\(index)",
            text: text,
            destinationRange: range,
            words: words,
            positionY: style.positionY,
            style: resolvedStyle
        )
    }

    private static func rgbPatch(_ color: ClipColorRGB) -> ColorRGBPatch {
        ColorRGBPatch(red: color.red, green: color.green, blue: color.blue)
    }

    /// Joins word texts: Whisper emits CJK tokens without spaces, while Latin
    /// words need one. Only ASCII alphanumeric neighbours get a space.
    static func joinTexts(_ texts: [String]) -> String {
        var result = ""
        for raw in texts {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let last = result.last, let first = trimmed.first,
               isLatinWordCharacter(last), isLatinWordCharacter(first) {
                result.append(" ")
            }
            result.append(trimmed)
        }
        return result
    }

    private static func isLatinWordCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }
}
