import EditTools
import Foundation
import TimelineCore

public enum LLMPlanError: Error, Equatable, Sendable {
    case emptyPlan
    case unknownAsset(String)
    case durationMismatch
    case musicTooShort
}

public enum LLMPlanCompiler {
    public static func compile(
        _ result: LLMPlanResult,
        targetDuration: RationalTime,
        catalog: MediaCatalog,
        frameRate: RationalTime
    ) throws -> EditPlan {
        let shots = try makeShots(
            result: result,
            target: targetDuration,
            catalog: catalog
        )
        let music = try makeMusic(
            result: result,
            target: targetDuration,
            catalog: catalog
        )
        return try EditPlan(
            name: result.plan.title,
            targetDuration: targetDuration,
            shots: shots,
            music: music,
            seed: 0
        )
    }

    private static func makeShots(
        result: LLMPlanResult,
        target: RationalTime,
        catalog: MediaCatalog
    ) throws -> [EditPlanShot] {
        guard !result.plan.shots.isEmpty else {
            throw LLMPlanError.emptyPlan
        }
        var shots: [EditPlanShot] = []
        var total = RationalTime.zero
        for (index, shot) in result.plan.shots.enumerated() {
            guard let asset = catalog.assets.first(
                where: { $0.id.description == shot.assetID }
            ) else {
                throw LLMPlanError.unknownAsset(shot.assetID)
            }
            let duration: RationalTime
            if index == result.plan.shots.count - 1 {
                do {
                    duration = try target - total
                } catch {
                    throw LLMPlanError.durationMismatch
                }
            } else {
                guard let converted = EditTime.time(
                    seconds: shot.durationSeconds,
                    denominator: 44100
                ) else {
                    throw LLMPlanError.durationMismatch
                }
                duration = converted
            }
            guard duration > .zero,
                  let sourceIn = EditTime.time(seconds: shot.sourceInSeconds) else {
                throw LLMPlanError.durationMismatch
            }
            let sourceEnd = try adding(sourceIn, duration)
            guard EditTime.seconds(sourceEnd) <= EditTime.seconds(asset.duration) + 1e-6 else {
                throw LLMPlanError.durationMismatch
            }
            shots.append(
                EditPlanShot(
                    assetID: asset.id,
                    sourceIn: sourceIn,
                    duration: duration
                )
            )
            total = try adding(total, duration)
        }
        guard total == target else {
            throw LLMPlanError.durationMismatch
        }
        return shots
    }

    private static func makeMusic(
        result: LLMPlanResult,
        target: RationalTime,
        catalog: MediaCatalog
    ) throws -> EditPlanMusic? {
        guard let musicID = result.plan.musicAssetID, !musicID.isEmpty else {
            return nil
        }
        guard let asset = catalog.assets.first(
            where: { $0.id.description == musicID }
        ) else {
            throw LLMPlanError.unknownAsset(musicID)
        }
        guard asset.duration >= target else {
            throw LLMPlanError.musicTooShort
        }
        return EditPlanMusic(
            assetID: asset.id,
            sourceIn: .zero,
            duration: target
        )
    }

    private static func adding(
        _ lhs: RationalTime,
        _ rhs: RationalTime
    ) throws -> RationalTime {
        do {
            return try lhs + rhs
        } catch {
            throw LLMPlanError.durationMismatch
        }
    }
}
