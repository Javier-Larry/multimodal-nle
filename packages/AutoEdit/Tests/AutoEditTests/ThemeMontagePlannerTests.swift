import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Theme montage planner")
struct ThemeMontagePlannerTests {
    private func makeCatalog() throws -> (MediaCatalog, [MediaAsset]) {
        guard let duration = EditTime.time(seconds: 10) else {
            throw EditPlanError.invalidShot(0)
        }
        let assets = [
            MediaAsset(url: URL(fileURLWithPath: "/tmp/a.mov"), duration: duration),
            MediaAsset(url: URL(fileURLWithPath: "/tmp/b.mov"), duration: duration)
        ]
        return (try MediaCatalog(assets: assets), assets)
    }

    @Test("lays out theme matches on the requested duration")
    func plansThemeMontage() throws {
        let (catalog, assets) = try makeCatalog()
        guard let target = EditTime.time(seconds: 8) else { return }
        var queries: [String] = []
        let plan = try ThemeMontagePlanner().plan(
            request: ThemeMontageRequest(
                title: "theme",
                theme: "蓝色科技感",
                targetDuration: target,
                style: .energetic,
                pacing: .fastCut
            ),
            catalog: catalog,
            search: { query in
                queries.append(query)
                return [
                    SemanticMatch(
                        assetID: assets[0].id.description,
                        sceneIndex: 0,
                        start: 0.5,
                        end: 4.5,
                        score: 0.4
                    ),
                    SemanticMatch(
                        assetID: assets[1].id.description,
                        sceneIndex: 1,
                        start: 1,
                        end: 4,
                        score: 0.3
                    )
                ]
            }
        )

        #expect(queries == ["蓝色科技感"])
        #expect(plan.targetDuration == target)
        #expect(plan.shots.count >= 2)
        let total = plan.shots.reduce(RationalTime.zero) { partial, shot in
            (try? partial + shot.duration) ?? partial
        }
        #expect(total == target)
        #expect(plan.shots.count > 4)
        for shot in plan.shots {
            #expect(shot.duration > .zero)
            #expect(shot.sourceIn >= .zero)
        }
    }

    @Test("no matching scenes fails instead of inventing media")
    func rejectsEmptyMatches() throws {
        let (catalog, _) = try makeCatalog()
        guard let target = EditTime.time(seconds: 4) else { return }
        #expect(throws: EditPlanError.noUsableAssets) {
            _ = try ThemeMontagePlanner().plan(
                request: ThemeMontageRequest(
                    title: "theme",
                    theme: "nothing",
                    targetDuration: target,
                    style: .vlog,
                    pacing: .moderate
                ),
                catalog: catalog,
                search: { _ in [] }
            )
        }
    }

    @Test("scenes shorter than a shot are filtered")
    func filtersShortScenes() throws {
        let (catalog, assets) = try makeCatalog()
        guard let target = EditTime.time(seconds: 6) else { return }
        #expect(throws: EditPlanError.noUsableAssets) {
            _ = try ThemeMontagePlanner().plan(
                request: ThemeMontageRequest(
                    title: "theme",
                    theme: "短",
                    targetDuration: target,
                    style: .energetic,
                    pacing: .fastCut
                ),
                catalog: catalog,
                search: { _ in
                    [
                        SemanticMatch(
                            assetID: assets[0].id.description,
                            sceneIndex: 0,
                            start: 0,
                            end: 0.1,
                            score: 0.2
                        )
                    ]
                }
            )
        }
    }
}
