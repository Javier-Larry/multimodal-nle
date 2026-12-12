import EditTools
import Foundation
import TimelineCore

/// Deterministic beat-montage planner (P1 restricted creativity).
///
/// It does not call a model. Given a brief, a beat grid, and media durations
/// it produces a small set of candidate plans that differ in rhythm pattern,
/// media order, and in-points. Candidates are pure data; the compiler turns the
/// winner into a project.
public struct BeatMontagePlanner: Sendable {
    public init() {}

    public func candidates(
        brief: CreativeBrief,
        beats: BeatGrid,
        catalog: MediaCatalog
    ) throws -> [EditPlan] {
        let context = try PlanningContext(
            brief: brief,
            beats: beats,
            catalog: catalog
        )
        return try (0..<brief.maxCandidates).map {
            try context.plan(variant: $0)
        }
    }

    static func patterns(for pacing: EditPacing) -> [[Int]] {
        switch pacing {
        case .fastCut:
            [[1, 1, 1, 2], [1, 1, 2], [2, 1, 1, 1], [1, 2, 1, 1]]
        case .moderate:
            [[2, 2, 4], [2, 4], [4, 2, 2], [2, 3, 3]]
        case .slowBurn:
            [[4, 4, 8], [4, 8], [8, 4], [4, 6, 6]]
        }
    }
}

/// Shared, validated inputs for every candidate of one run.
private struct PlanningContext {
    let brief: CreativeBrief
    let catalog: MediaCatalog
    let musicID: AssetID
    let usableAssets: [MediaAsset]
    let boundaryTimes: [RationalTime]
    let patterns: [[Int]]

    init(
        brief: CreativeBrief,
        beats: BeatGrid,
        catalog: MediaCatalog
    ) throws {
        guard let musicID = brief.musicAssetID else {
            throw EditPlanError.missingMusic
        }
        guard let music = catalog.asset(musicID) else {
            throw EditPlanError.unknownAsset(musicID)
        }
        guard music.duration >= brief.targetDuration else {
            throw EditPlanError.musicTooShort
        }
        let usableAssets = catalog.assets.filter { $0.id != musicID }
        guard !usableAssets.isEmpty else {
            throw EditPlanError.noUsableAssets
        }
        let boundaryTimes = try Self.boundaries(
            beats: beats,
            targetDuration: brief.targetDuration
        )
        guard boundaryTimes.count >= 4 else {
            throw EditPlanError.musicTooShort
        }
        self.brief = brief
        self.catalog = catalog
        self.musicID = musicID
        self.usableAssets = usableAssets
        self.boundaryTimes = boundaryTimes
        self.patterns = BeatMontagePlanner.patterns(for: brief.pacing)
    }

    func plan(variant: Int) throws -> EditPlan {
        var rng = SeededRandom(
            seed: brief.seed &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(variant)
        )
        let intervalCount = boundaryTimes.count - 1
        var pattern = patterns[variant % patterns.count]
        var slots = Self.shotSlots(intervalCount: intervalCount, pattern: pattern)
        if slots.count < brief.mustInclude.count {
            guard intervalCount >= brief.mustInclude.count else {
                throw EditPlanError.insufficientShots(
                    needed: brief.mustInclude.count,
                    available: slots.count
                )
            }
            pattern = Array(repeating: 1, count: intervalCount)
            slots = Self.shotSlots(intervalCount: intervalCount, pattern: pattern)
        }
        let durations = try slots.map { slot in
            try boundaryTimes[slot.end] - boundaryTimes[slot.start]
        }
        let assignments = try assignAssets(
            durations: durations,
            rng: &rng
        )
        let shots = try makeShots(
            durations: durations,
            assignments: assignments,
            rng: &rng
        )
        let label = pattern.map(String.init).joined(separator: "-")
        return try EditPlan(
            name: "候选 \(variant + 1) · 节奏 \(label)",
            targetDuration: brief.targetDuration,
            shots: shots,
            music: EditPlanMusic(
                assetID: musicID,
                sourceIn: .zero,
                duration: brief.targetDuration
            ),
            seed: brief.seed &+ UInt64(variant)
        )
    }

    private func makeShots(
        durations: [RationalTime],
        assignments: [AssetID?],
        rng: inout SeededRandom
    ) throws -> [EditPlanShot] {
        var shots: [EditPlanShot] = []
        for index in durations.indices {
            guard let assetID = assignments[index],
                  let asset = catalog.asset(assetID) else {
                throw EditPlanError.noUsableAssets
            }
            guard durations[index] <= asset.duration else {
                throw EditPlanError.assetTooShort(assetID)
            }
            shots.append(
                EditPlanShot(
                    assetID: assetID,
                    sourceIn: inPoint(
                        for: durations[index],
                        asset: asset,
                        rng: &rng
                    ),
                    duration: durations[index]
                )
            )
        }
        return shots
    }

    // MARK: - Rhythm

    /// Beat times plus the start and the (possibly off-grid) end of the brief.
    /// Cuts stay on detected beats; only the last shot absorbs the remainder.
    private static func boundaries(
        beats: BeatGrid,
        targetDuration: RationalTime
    ) throws -> [RationalTime] {
        let targetSeconds = EditTime.seconds(targetDuration)
        var times: [RationalTime] = [.zero]
        for beat in beats.beats {
            let seconds = EditTime.seconds(beat.time)
            // Skip beats hugging the start or the end: a 0.02 s shot is not an
            // edit, it is a glitch frame.
            guard seconds > 0.12, targetSeconds - seconds > 0.12 else { continue }
            if let last = times.last, beat.time <= last { continue }
            times.append(beat.time)
        }
        guard times.count >= 3 else {
            throw EditPlanError.musicTooShort
        }
        times.append(targetDuration)
        return times
    }

    private struct ShotSlot {
        let start: Int
        let end: Int
    }

    private static func shotSlots(
        intervalCount: Int,
        pattern: [Int]
    ) -> [ShotSlot] {
        guard !pattern.isEmpty else {
            return (0..<intervalCount).map { ShotSlot(start: $0, end: $0 + 1) }
        }
        var slots: [ShotSlot] = []
        var cursor = 0
        var index = 0
        while cursor < intervalCount {
            var take = pattern[index % pattern.count]
            take = min(take, intervalCount - cursor)
            slots.append(ShotSlot(start: cursor, end: cursor + take))
            cursor += take
            index += 1
        }
        return slots
    }

    // MARK: - Casting

    private func assignAssets(
        durations: [RationalTime],
        rng: inout SeededRandom
    ) throws -> [AssetID?] {
        var assignments = [AssetID?](repeating: nil, count: durations.count)
        try pin(durations: durations, into: &assignments)
        let order = usableAssets.shuffled(using: &rng)
        var pointer = 0
        for index in durations.indices where assignments[index] == nil {
            let duration = durations[index]
            var chosen: MediaAsset?
            for attempt in 0..<order.count {
                let candidate = order[(pointer + attempt) % order.count]
                guard candidate.duration >= duration else { continue }
                if index > 0,
                   assignments[index - 1] == candidate.id,
                   order.count > 1 {
                    continue
                }
                chosen = candidate
                pointer = (pointer + attempt + 1) % order.count
                break
            }
            guard let chosen else {
                let fallback = usableAssets.first
                guard let fallback else {
                    throw EditPlanError.noUsableAssets
                }
                throw EditPlanError.assetTooShort(fallback.id)
            }
            assignments[index] = chosen.id
        }
        return assignments
    }

    private func pin(
        durations: [RationalTime],
        into assignments: inout [AssetID?]
    ) throws {
        var pinned: [Int] = []
        for (rank, assetID) in brief.mustInclude.enumerated() {
            guard catalog.asset(assetID) != nil else {
                throw EditPlanError.unknownAsset(assetID)
            }
            var index = (rank * durations.count) / max(1, brief.mustInclude.count)
            while pinned.contains(index), index < durations.count - 1 {
                index += 1
            }
            pinned.append(index)
            assignments[index] = assetID
        }
    }

    private func inPoint(
        for duration: RationalTime,
        asset: MediaAsset,
        rng: inout SeededRandom
    ) -> RationalTime {
        let available = EditTime.seconds(asset.duration) - EditTime.seconds(duration)
        guard available > 0.001 else { return .zero }
        let maxMilliseconds = Int64((available * 1000).rounded(.down))
        guard maxMilliseconds > 0 else { return .zero }
        let milliseconds = Int64.random(in: 0...maxMilliseconds, using: &rng)
        return (try? RationalTime(num: milliseconds, den: 1000)) ?? .zero
    }
}
