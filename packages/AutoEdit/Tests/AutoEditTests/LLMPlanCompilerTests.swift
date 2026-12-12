import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("LLM plan compiler")
struct LLMPlanCompilerTests {
    private struct CatalogFixture {
        let catalog: MediaCatalog
        let first: MediaAsset
        let second: MediaAsset
    }

    private func makeCatalog() throws -> CatalogFixture {
        guard let duration = EditTime.time(seconds: 10) else {
            throw LLMPlanError.durationMismatch
        }
        let first = MediaAsset(url: URL(fileURLWithPath: "/tmp/a.mov"), duration: duration)
        let second = MediaAsset(url: URL(fileURLWithPath: "/tmp/b.mov"), duration: duration)
        return CatalogFixture(
            catalog: try MediaCatalog(assets: [first, second]),
            first: first,
            second: second
        )
    }

    private func makeResult(
        shots: [LLMPlanShot],
        music: String? = nil
    ) -> LLMPlanResult {
        LLMPlanResult(
            plan: LLMPlanPayload(title: "llm", shots: shots, musicAssetID: music),
            provider: "openai",
            model: "test",
            storyboardFrames: 2
        )
    }

    @Test("converts seconds into a validated edit plan")
    func compilesPlan() throws {
        let fixture = try makeCatalog()
        let catalog = fixture.catalog
        let first = fixture.first
        let second = fixture.second
        guard let target = EditTime.time(seconds: 3) else { return }
        let result = makeResult(
            shots: [
                LLMPlanShot(assetID: first.id.description, sourceInSeconds: 0, durationSeconds: 1.5),
                LLMPlanShot(assetID: second.id.description, sourceInSeconds: 1, durationSeconds: 1.5)
            ],
            music: first.id.description
        )
        let plan = try LLMPlanCompiler.compile(
            result,
            targetDuration: target,
            catalog: catalog,
            frameRate: try RationalTime(num: 30, den: 1)
        )
        #expect(plan.shots.count == 2)
        #expect(plan.targetDuration == target)
        #expect(plan.music?.assetID == first.id)
    }

    @Test("unknown assets are rejected")
    func rejectsUnknownAsset() throws {
        let fixture = try makeCatalog()
        let catalog = fixture.catalog
        guard let target = EditTime.time(seconds: 2) else { return }
        let result = makeResult(
            shots: [
                LLMPlanShot(assetID: "missing", sourceInSeconds: 0, durationSeconds: 2)
            ]
        )
        #expect(throws: LLMPlanError.self) {
            _ = try LLMPlanCompiler.compile(
                result,
                targetDuration: target,
                catalog: catalog,
                frameRate: try RationalTime(num: 30, den: 1)
            )
        }
    }

    @Test("out-of-range source slices are rejected")
    func rejectsOutOfRange() throws {
        let fixture = try makeCatalog()
        let catalog = fixture.catalog
        let first = fixture.first
        guard let target = EditTime.time(seconds: 2) else { return }
        let result = makeResult(
            shots: [
                LLMPlanShot(assetID: first.id.description, sourceInSeconds: 9, durationSeconds: 2)
            ]
        )
        #expect(throws: LLMPlanError.self) {
            _ = try LLMPlanCompiler.compile(
                result,
                targetDuration: target,
                catalog: catalog,
                frameRate: try RationalTime(num: 30, den: 1)
            )
        }
    }
}
