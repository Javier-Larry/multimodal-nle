import EditTools
import Foundation
import TimelineCore

/// Inputs for the local theme planner.
public struct ThemeMontageRequest: Sendable {
    public let title: String
    public let theme: String
    public let targetDuration: RationalTime
    public let style: EditStyle
    public let pacing: EditPacing
    public let musicAssetID: AssetID?
    public let excludedAssetIDs: [AssetID]

    public init(
        title: String,
        theme: String,
        targetDuration: RationalTime,
        style: EditStyle,
        pacing: EditPacing,
        musicAssetID: AssetID? = nil,
        excludedAssetIDs: [AssetID] = []
    ) {
        self.title = title
        self.theme = theme
        self.targetDuration = targetDuration
        self.style = style
        self.pacing = pacing
        self.musicAssetID = musicAssetID
        self.excludedAssetIDs = excludedAssetIDs
    }
}

/// A local, model-free planner for P3 demos and offline use.
///
/// It asks the semantic index for scenes that match a theme sentence, then
/// lays them out as a paced montage. No cloud call and no key.
public struct ThemeMontagePlanner: Sendable {
    public init() {}

    public func plan(
        request: ThemeMontageRequest,
        catalog: MediaCatalog,
        search: (String) throws -> [SemanticMatch]
    ) throws -> EditPlan {
        let shots = try layout(
            request: request,
            catalog: catalog,
            search: search
        )
        return try EditPlan(
            name: request.title,
            targetDuration: request.targetDuration,
            shots: shots,
            music: try music(for: request, catalog: catalog),
            seed: 0
        )
    }

    private func layout(
        request: ThemeMontageRequest,
        catalog: MediaCatalog,
        search: (String) throws -> [SemanticMatch]
    ) throws -> [EditPlanShot] {
        let targetSeconds = EditTime.seconds(request.targetDuration)
        let mean = StructuralEvaluator.durationTargets(
            style: request.style,
            pacing: request.pacing
        ).meanSeconds
        let shotCount = max(2, Int((targetSeconds / mean).rounded()))
        let baseSeconds = targetSeconds / Double(shotCount)
        let lastSeconds = targetSeconds - baseSeconds * Double(shotCount - 1)
        let required = max(baseSeconds, lastSeconds)

        let matches = try search(request.theme).filter {
            sceneLength($0, in: catalog, request: request) >= required
        }
        guard !matches.isEmpty else {
            throw EditPlanError.noUsableAssets
        }
        var shots: [EditPlanShot] = []
        var total = RationalTime.zero
        for index in 0..<shotCount {
            let match = matches[index % matches.count]
            guard let asset = asset(for: match, in: catalog, request: request) else {
                continue
            }
            let duration = try shotDuration(
                index: index,
                shotCount: shotCount,
                baseSeconds: baseSeconds,
                target: request.targetDuration,
                total: total
            )
            guard let sourceIn = EditTime.time(seconds: match.start) else {
                throw EditPlanError.invalidShot(index)
            }
            let sourceEnd = try adding(sourceIn, duration)
            guard EditTime.seconds(sourceEnd) <= match.end + 1e-6 else {
                throw EditPlanError.sourceOutOfRange(asset.id)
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
        return shots
    }

    private func shotDuration(
        index: Int,
        shotCount: Int,
        baseSeconds: Double,
        target: RationalTime,
        total: RationalTime
    ) throws -> RationalTime {
        if index == shotCount - 1 {
            return try subtracting(target, total)
        }
        guard let base = EditTime.time(seconds: baseSeconds, denominator: 1000) else {
            throw EditPlanError.invalidShot(index)
        }
        return base
    }

    private func sceneLength(
        _ match: SemanticMatch,
        in catalog: MediaCatalog,
        request: ThemeMontageRequest
    ) -> Double {
        guard let asset = asset(for: match, in: catalog, request: request) else {
            return 0
        }
        return min(match.end, EditTime.seconds(asset.duration)) - match.start
    }

    private func asset(
        for match: SemanticMatch,
        in catalog: MediaCatalog,
        request: ThemeMontageRequest
    ) -> MediaAsset? {
        guard let asset = catalog.assets.first(
            where: { $0.id.description == match.assetID }
        ) else {
            return nil
        }
        guard !request.excludedAssetIDs.contains(asset.id) else {
            return nil
        }
        return asset
    }

    private func music(
        for request: ThemeMontageRequest,
        catalog: MediaCatalog
    ) throws -> EditPlanMusic? {
        guard let musicAssetID = request.musicAssetID else { return nil }
        guard let asset = catalog.asset(musicAssetID),
              asset.duration >= request.targetDuration else {
            throw EditPlanError.musicTooShort
        }
        return EditPlanMusic(
            assetID: musicAssetID,
            sourceIn: .zero,
            duration: request.targetDuration
        )
    }

    private func adding(
        _ lhs: RationalTime,
        _ rhs: RationalTime
    ) throws -> RationalTime {
        do {
            return try lhs + rhs
        } catch {
            throw EditPlanError.invalidShot(0)
        }
    }

    private func subtracting(
        _ lhs: RationalTime,
        _ rhs: RationalTime
    ) throws -> RationalTime {
        do {
            return try lhs - rhs
        } catch {
            throw EditPlanError.durationMismatch
        }
    }
}
