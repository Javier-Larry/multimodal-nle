import EditTools
import Foundation
import TimelineCore

/// Padding and clamp rules for turning selected timeline words into removal
/// ranges. Padding never crosses the optional timeline bounds and never
/// reaches into negative timeline time.
public struct WordRemovalOptions: Hashable, Sendable {
    /// Extra time trimmed on both sides of the selected words so speech tails
    /// and breath gaps disappear with the words. Clamped at zero.
    public var padding: RationalTime
    /// Earliest destination time padding may reach (normally zero).
    public var lowerBound: RationalTime
    /// Latest destination time padding may reach; nil leaves the right edge
    /// unbounded.
    public var upperBound: RationalTime?

    public static let defaultPadding: RationalTime =
        (try? RationalTime(num: 20, den: 1_000)) ?? .zero

    public init(
        padding: RationalTime? = nil,
        lowerBound: RationalTime = .zero,
        upperBound: RationalTime? = nil
    ) {
        self.padding = padding ?? Self.defaultPadding
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }

    public static let `default` = WordRemovalOptions()
}

/// One merged destination range plus the selected words it covers.
public struct WordRemovalRange: Codable, Hashable, Sendable {
    public let range: TimeRange
    public let wordIDs: [String]

    public init(range: TimeRange, wordIDs: [String]) {
        self.range = range
        self.wordIDs = wordIDs
    }
}

/// `ripple_delete` calls for one track. `ranges` are sorted ascending; the
/// calls are emitted in descending order because each deletion shifts later
/// clips left, so deleting from the end keeps every later range anchored at
/// its original destination time.
public struct RippleDeletePlan: Codable, Sendable {
    public let sequenceID: SequenceID
    public let trackID: TrackID
    public let ranges: [TimeRange]
    public let orderedCalls: [RippleDeleteArgs]

    public init(
        sequenceID: SequenceID,
        trackID: TrackID,
        ranges: [TimeRange],
        orderedCalls: [RippleDeleteArgs]
    ) {
        self.sequenceID = sequenceID
        self.trackID = trackID
        self.ranges = ranges
        self.orderedCalls = orderedCalls
    }
}

/// Pure word-selection editing: merge selected destination ranges into safe
/// `ripple_delete` ranges and produce EditTools calls/plans.
public enum WordRemovalPlanner {
    /// Merges adjacent/overlapping destination ranges of selected words after
    /// padding and clamping. Always sorted ascending, non-overlapping and
    /// non-empty.
    public static func wordRemovalRanges(
        selectedWords: [TimelineWord],
        options: WordRemovalOptions = .default
    ) -> [TimeRange] {
        mergedRanges(selectedWords: selectedWords, options: options).map(\.range)
    }

    /// Same merging rules, also returning which selected words each merged
    /// range covers (in input order, deduplicated).
    public static func mergedRanges(
        selectedWords: [TimelineWord],
        options: WordRemovalOptions = .default
    ) -> [WordRemovalRange] {
        let padding = options.padding < .zero ? .zero : options.padding
        let entries = selectedWords
            .compactMap { expandedEntry(for: $0, padding: padding, options: options) }
            .sorted { lhs, rhs in
                if lhs.range.start != rhs.range.start {
                    return lhs.range.start < rhs.range.start
                }
                return lhs.range.duration < rhs.range.duration
            }
        var merged: [WordRemovalRange] = []
        for entry in entries {
            if let last = merged.last, entry.range.start <= last.range.end {
                let end = max(last.range.end, entry.range.end)
                guard let range = try? TimeRange(start: last.range.start, end: end) else {
                    continue
                }
                var ids = last.wordIDs
                for id in entry.wordIDs where !ids.contains(id) {
                    ids.append(id)
                }
                merged[merged.count - 1] = WordRemovalRange(range: range, wordIDs: ids)
            } else {
                merged.append(entry)
            }
        }
        return merged
    }

    /// Groups selected words per track and emits `ripple_delete` plans. Tracks
    /// appear in first-seen order; each plan's calls are safe to apply
    /// sequentially in the given order.
    public static func rippleDeletePlans(
        selectedWords: [TimelineWord],
        sequenceID: SequenceID,
        options: WordRemovalOptions = .default
    ) -> [RippleDeletePlan] {
        var trackOrder: [TrackID] = []
        var grouped: [TrackID: [TimelineWord]] = [:]
        for word in selectedWords {
            if grouped[word.trackID] == nil {
                trackOrder.append(word.trackID)
            }
            grouped[word.trackID, default: []].append(word)
        }
        return trackOrder.map { trackID in
            let ranges = mergedRanges(
                selectedWords: grouped[trackID] ?? [],
                options: options
            ).map(\.range)
            let orderedCalls = ranges.reversed().map { range in
                RippleDeleteArgs(sequenceID: sequenceID, trackID: trackID, range: range)
            }
            return RippleDeletePlan(
                sequenceID: sequenceID,
                trackID: trackID,
                ranges: ranges,
                orderedCalls: orderedCalls
            )
        }
    }

    // MARK: - EditTools arguments and calls

    /// `ripple_delete` arguments as the JSON the tool catalog expects.
    public static func rippleDeleteArguments(
        sequenceID: SequenceID,
        trackID: TrackID,
        range: TimeRange
    ) throws -> JSONValue {
        try TranscriptToolJSON.arguments(
            RippleDeleteArgs(sequenceID: sequenceID, trackID: trackID, range: range)
        )
    }

    /// Typed invocation for `EditTools.ToolEngine`.
    public static func rippleDeleteInvocation(
        sequenceID: SequenceID,
        trackID: TrackID,
        range: TimeRange
    ) throws -> ToolInvocation {
        try ToolInvocation.make(
            tool: "ripple_delete",
            arguments: try rippleDeleteArguments(
                sequenceID: sequenceID,
                trackID: trackID,
                range: range
            )
        )
    }

    /// Complete `ToolCall` (invocation + expected timeline version).
    public static func rippleDeleteToolCall(
        sequenceID: SequenceID,
        trackID: TrackID,
        range: TimeRange,
        expectedTimelineVersion: Int
    ) throws -> ToolCall {
        ToolCall(
            invocation: try rippleDeleteInvocation(
                sequenceID: sequenceID,
                trackID: trackID,
                range: range
            ),
            expectedTimelineVersion: expectedTimelineVersion
        )
    }

    /// One `ripple_delete` call as decodable `ToolCall` JSON.
    public static func rippleDeleteCallJSON(
        sequenceID: SequenceID,
        trackID: TrackID,
        range: TimeRange,
        expectedTimelineVersion: Int
    ) throws -> JSONValue {
        TranscriptToolJSON.call(
            tool: "ripple_delete",
            arguments: try rippleDeleteArguments(
                sequenceID: sequenceID,
                trackID: trackID,
                range: range
            ),
            expectedTimelineVersion: expectedTimelineVersion
        )
    }

    /// A single atomic `ToolPlan` for one track's ranges, ordered so every
    /// call applies at its original destination time.
    public static func rippleDeleteToolPlan(
        sequenceID: SequenceID,
        trackID: TrackID,
        ranges: [TimeRange],
        expectedTimelineVersion: Int,
        planID: UUID = UUID()
    ) throws -> ToolPlan {
        let invocations = try ranges.reversed().map { range in
            try rippleDeleteInvocation(sequenceID: sequenceID, trackID: trackID, range: range)
        }
        return ToolPlan(
            planID: planID,
            expectedTimelineVersion: expectedTimelineVersion,
            invocations: invocations
        )
    }

    /// Whole-timeline `ripple_delete` plan JSON: one call per merged range of
    /// every track, descending so earlier deletions never shift later targets.
    public static func rippleDeletePlanJSON(
        selectedWords: [TimelineWord],
        sequenceID: SequenceID,
        options: WordRemovalOptions = .default,
        expectedTimelineVersion: Int,
        planID: UUID = UUID()
    ) throws -> JSONValue {
        let plans = rippleDeletePlans(
            selectedWords: selectedWords,
            sequenceID: sequenceID,
            options: options
        )
        var calls: [JSONValue] = []
        for plan in plans {
            for range in plan.ranges.reversed() {
                calls.append(
                    try TranscriptToolJSON.call(
                        tool: "ripple_delete",
                        arguments: try rippleDeleteArguments(
                            sequenceID: sequenceID,
                            trackID: plan.trackID,
                            range: range
                        ),
                        expectedTimelineVersion: expectedTimelineVersion
                    )
                )
            }
        }
        return TranscriptToolJSON.plan(
            calls: calls,
            expectedTimelineVersion: expectedTimelineVersion,
            planID: planID
        )
    }

    // MARK: - Helpers

    private static func expandedEntry(
        for word: TimelineWord,
        padding: RationalTime,
        options: WordRemovalOptions
    ) -> WordRemovalRange? {
        guard let base = word.destinationRange else { return nil }
        let rawStart = (try? base.start - padding) ?? base.start
        let rawEnd = (try? base.end + padding) ?? base.end
        let start = max(rawStart, options.lowerBound)
        let end = options.upperBound.map { min(rawEnd, $0) } ?? rawEnd
        guard end > start, let range = try? TimeRange(start: start, end: end) else {
            return nil
        }
        return WordRemovalRange(range: range, wordIDs: [word.id])
    }
}

/// Shared encoding for EditTools tool-call envelopes so the transcript helpers
/// produce exactly the JSON shape `ToolCall`/`ToolPlan` decode.
enum TranscriptToolJSON {
    static func arguments(_ value: some Encodable) throws -> JSONValue {
        try JSONValue.encoding(value)
    }

    static func call(
        tool: String,
        arguments: JSONValue,
        expectedTimelineVersion: Int
    ) -> JSONValue {
        .object([
            "tool": .string(tool),
            "arguments": arguments,
            "expected_timeline_version": .integer(Int64(expectedTimelineVersion))
        ])
    }

    static func plan(
        calls: [JSONValue],
        expectedTimelineVersion: Int,
        planID: UUID
    ) -> JSONValue {
        .object([
            "plan_id": .string(planID.uuidString.lowercased()),
            "expected_timeline_version": .integer(Int64(expectedTimelineVersion)),
            "calls": .array(calls)
        ])
    }
}
