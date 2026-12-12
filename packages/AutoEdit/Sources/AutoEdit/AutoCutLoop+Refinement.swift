import EditTools
import Foundation
import TimelineCore

extension AutoCutLoop {
/// Local moves that keep every cut on a beat: slide a cut one beat, merge
/// two shots, or split a long shot. Merges and splits change the shot count
/// and therefore the mean shot length, which sliding alone can never do.
func refineOnce(
    from current: EditCandidate
) -> (candidate: EditCandidate, description: String)? {
    var bestNeighbor: EditCandidate?
    var bestDescription = ""
    for neighbor in neighborPlans(of: current.plan) {
        guard let compiled = try? EditPlanCompiler.compile(
            plan: neighbor.plan,
            catalog: catalog,
            frameRate: frameRate
        ) else {
            continue
        }
        let evaluated = candidate(plan: neighbor.plan, compiled: compiled)
        guard evaluated.rank > (bestNeighbor?.rank ?? current.rank) else {
            continue
        }
        bestNeighbor = evaluated
        bestDescription = neighbor.description
    }
    guard let bestNeighbor else { return nil }
    return (bestNeighbor, bestDescription)
}

func neighborPlans(
    of plan: EditPlan
) -> [(plan: EditPlan, description: String)] {
    var neighbors: [(EditPlan, String)] = []
    for boundary in 1..<plan.shots.count {
        for direction in [-1, 1] {
            guard let shifted = shiftedPlan(
                plan: plan,
                boundary: boundary,
                direction: direction
            ) else {
                continue
            }
            let move = direction > 0 ? "后移" : "前移"
            neighbors.append((shifted, "切点 \(boundary) \(move) 1 拍"))
        }
        if let merged = mergedPlan(plan: plan, boundary: boundary) {
            neighbors.append((merged, "合并切点 \(boundary)"))
        }
    }
    for index in plan.shots.indices {
        if let split = splitPlan(plan: plan, shotIndex: index) {
            neighbors.append((split, "拆分镜 \(index + 1)"))
        }
    }
    return neighbors
}

/// Slides one cut by exactly one beat. Both neighbouring shots keep their
/// in-points, so the beat grid stays aligned and only the duration
/// distribution changes.
func shiftedPlan(
    plan: EditPlan,
    boundary: Int,
    direction: Int
) -> EditPlan? {
    let period = beats.beatPeriod
    guard period > .zero,
          boundary > 0,
          boundary < plan.shots.count else {
        return nil
    }
    let previousIndex = boundary - 1
    let previous = plan.shots[previousIndex]
    let current = plan.shots[boundary]
    let previousDuration: RationalTime
    let currentDuration: RationalTime
    do {
        if direction > 0 {
            guard previous.duration > period else { return nil }
            previousDuration = try previous.duration + period
            currentDuration = try current.duration - period
        } else {
            guard current.duration > period else { return nil }
            previousDuration = try previous.duration - period
            currentDuration = try current.duration + period
        }
    } catch {
        return nil
    }
    guard previousDuration > .zero, currentDuration > .zero else {
        return nil
    }
    guard fits(
        inPoint: previous.sourceIn,
        duration: previousDuration,
        assetID: previous.assetID
    ), fits(
        inPoint: current.sourceIn,
        duration: currentDuration,
        assetID: current.assetID
    ) else {
        return nil
    }
    var shots = plan.shots
    shots[previousIndex] = EditPlanShot(
        assetID: previous.assetID,
        sourceIn: previous.sourceIn,
        duration: previousDuration
    )
    shots[boundary] = EditPlanShot(
        assetID: current.assetID,
        sourceIn: current.sourceIn,
        duration: currentDuration
    )
    return refinedPlan(plan: plan, shots: shots)
}

func mergedPlan(plan: EditPlan, boundary: Int) -> EditPlan? {
    guard boundary > 0, boundary < plan.shots.count else { return nil }
    let previous = plan.shots[boundary - 1]
    let current = plan.shots[boundary]
    guard let combined = try? previous.duration + current.duration else {
        return nil
    }
    // Keep the existing in-point when the take can cover the merge;
    // otherwise restart the longer shot at the head of a take that fits.
    let candidates: [(AssetID, RationalTime)] = [
        (previous.assetID, previous.sourceIn),
        (previous.assetID, .zero),
        (current.assetID, .zero)
    ] + catalog.assets.map { ($0.id, .zero) }
    guard let fit = candidates.first(where: {
        fits(inPoint: $0.1, duration: combined, assetID: $0.0)
    }) else {
        return nil
    }
    var shots = plan.shots
    shots[boundary - 1] = EditPlanShot(
        assetID: fit.0,
        sourceIn: fit.1,
        duration: combined
    )
    shots.remove(at: boundary)
    return refinedPlan(plan: plan, shots: shots)
}

func splitPlan(plan: EditPlan, shotIndex: Int) -> EditPlan? {
    let period = beats.beatPeriod
    guard period > .zero, shotIndex < plan.shots.count else { return nil }
    let shot = plan.shots[shotIndex]
    guard let headDuration = try? shot.duration - period,
          headDuration > .zero,
          let sourceEnd = try? shot.sourceIn + headDuration else {
        return nil
    }
    guard let tail = tailShot(
        duration: period,
        excluding: shot.assetID,
        currentSourceEnd: sourceEnd
    ) else {
        return nil
    }
    var shots = plan.shots
    shots[shotIndex] = EditPlanShot(
        assetID: shot.assetID,
        sourceIn: shot.sourceIn,
        duration: headDuration
    )
    shots.insert(
        EditPlanShot(
            assetID: tail.assetID,
            sourceIn: tail.sourceIn,
            duration: period
        ),
        at: shotIndex + 1
    )
    return refinedPlan(plan: plan, shots: shots)
}

func tailShot(
    duration: RationalTime,
    excluding assetID: AssetID,
    currentSourceEnd: RationalTime
) -> (assetID: AssetID, sourceIn: RationalTime)? {
    for asset in catalog.assets
    where asset.id != assetID && asset.duration >= duration {
        return (asset.id, .zero)
    }
    // Fall back to the second half of the same source clip when it exists.
    if let asset = catalog.asset(assetID),
       let end = try? currentSourceEnd + duration,
       end <= asset.duration {
        return (assetID, currentSourceEnd)
    }
    return nil
}

func fits(
    inPoint: RationalTime,
    duration: RationalTime,
    assetID: AssetID
) -> Bool {
    guard let asset = catalog.asset(assetID),
          let end = try? inPoint + duration else {
        return false
    }
    return end <= asset.duration
}

func refinedPlan(
    plan: EditPlan,
    shots: [EditPlanShot]
) -> EditPlan? {
    try? EditPlan(
        name: "\(plan.name) · 精炼",
        targetDuration: plan.targetDuration,
        shots: shots,
        music: plan.music,
        seed: plan.seed
    )
}
}
