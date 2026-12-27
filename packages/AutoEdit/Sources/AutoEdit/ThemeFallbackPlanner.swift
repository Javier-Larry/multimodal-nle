import EditTools
import Foundation
import TimelineCore

/// Last-resort visual plan for a theme cut when the cloud shot planner returns
/// an invalid plan (most often because its shots do not sum to the target).
///
/// It walks the user's local visuals in catalogue order, taking a bounded
/// contiguous source range from each asset and wrapping when the target is
/// longer than one pass. The result is a normal `EditPlan`, so it still goes
/// through the same caption, look, compile and undo paths as a cloud plan.
public enum ThemeFallbackPlanner {
    public static func plan(
        name: String,
        targetDuration: RationalTime,
        visuals: [MediaAsset],
        style: EditStyle,
        pacing: EditPacing
    ) throws -> EditPlan {
        guard !visuals.isEmpty else { throw ThemeReelError.emptyShots }
        guard targetDuration > .zero else { throw ThemeReelError.invalidDuration }
        let maxShot = try maximumShot(pacing: pacing)
        var shots: [EditPlanShot] = []
        var remaining = targetDuration
        var index = 0
        var iterations = 0
        while remaining > .zero, iterations < 10_000 {
            iterations += 1
            let asset = visuals[index % visuals.count]
            index += 1
            guard asset.duration > .zero else { continue }
            let take = min(remaining, asset.duration, maxShot)
            guard take > .zero else { continue }
            shots.append(
                EditPlanShot(
                    assetID: asset.id,
                    sourceIn: .zero,
                    duration: take
                )
            )
            remaining = try remaining - take
        }
        guard remaining == .zero, !shots.isEmpty else {
            throw ThemeReelError.invalidDuration
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try EditPlan(
            name: title.isEmpty ? "主题成片" : title,
            targetDuration: targetDuration,
            shots: shots,
            music: nil,
            seed: 1
        )
    }

    private static func maximumShot(pacing: EditPacing) throws -> RationalTime {
        let seconds: Double
        switch pacing {
        case .fastCut: seconds = 2.5
        case .moderate: seconds = 3.5
        case .slowBurn: seconds = 5.0
        }
        guard let value = EditTime.time(seconds: seconds, denominator: 1000) else {
            throw ThemeReelError.invalidDuration
        }
        return value
    }
}
