import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Beat montage planner")
struct BeatMontagePlannerTests {
    @Test("candidates cover the brief with beat-aligned cuts")
    func candidatesCoverBrief() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            mustInclude: Array(fixture.visualIDs.prefix(2))
        )

        let plans = try BeatMontagePlanner().candidates(
            brief: brief,
            beats: beats,
            catalog: fixture.catalog
        )

        #expect(plans.count == 4)
        #expect(Set(plans.map(\.name)).count == 4)
        #expect(Set(plans.map(\.shots.count)).count > 1)
        let beatTimes = Set(beats.beats.map(\.time))
        for plan in plans {
            #expect(plan.targetDuration == brief.targetDuration)
            var total = RationalTime.zero
            for shot in plan.shots {
                total = try total + shot.duration
                #expect(shot.duration > .zero)
            }
            #expect(total == brief.targetDuration)
            let used = Set(plan.shots.map(\.assetID))
            for assetID in brief.mustInclude {
                #expect(used.contains(assetID))
            }
            for cut in plan.cutTimes {
                #expect(beatTimes.contains(cut))
            }
            #expect(plan.music?.duration == brief.targetDuration)
        }
    }

    @Test("the same seed reproduces identical candidates")
    func deterministicCandidates() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )
        let planner = BeatMontagePlanner()
        let first = try planner.candidates(
            brief: brief,
            beats: beats,
            catalog: fixture.catalog
        )
        let second = try planner.candidates(
            brief: brief,
            beats: beats,
            catalog: fixture.catalog
        )

        #expect(first == second)
        var different = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            seed: 99
        )
        different.title = "other seed"
        let third = try planner.candidates(
            brief: different,
            beats: beats,
            catalog: fixture.catalog
        )
        #expect(first != third)
    }

    @Test("a music-less brief is rejected")
    func missingMusic() throws {
        let fixture = try AutoEditFixtures.catalog()
        let beats = try AutoEditFixtures.beats()
        var brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )
        brief.musicAssetID = nil

        #expect(throws: EditPlanError.missingMusic) {
            _ = try BeatMontagePlanner().candidates(
                brief: brief,
                beats: beats,
                catalog: fixture.catalog
            )
        }
    }

    @Test("music shorter than the target is rejected")
    func shortMusic() throws {
        let fixture = try AutoEditFixtures.catalog(musicSeconds: 8)
        let beats = try AutoEditFixtures.beats(seconds: 8)
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )

        #expect(throws: EditPlanError.self) {
            _ = try BeatMontagePlanner().candidates(
                brief: brief,
                beats: beats,
                catalog: fixture.catalog
            )
        }
    }

    @Test("a catalog without visual media is rejected")
    func noVisuals() throws {
        let fixture = try AutoEditFixtures.catalog(assetCount: 0)
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID
        )

        #expect(throws: EditPlanError.noUsableAssets) {
            _ = try BeatMontagePlanner().candidates(
                brief: brief,
                beats: beats,
                catalog: fixture.catalog
            )
        }
    }

    @Test("a pinned asset that cannot fill its slot is rejected")
    func pinnedAssetTooShort() throws {
        let fixture = try AutoEditFixtures.catalog()
        guard let shortDuration = EditTime.time(seconds: 0.1) else {
            return
        }
        let short = MediaAsset(
            url: URL(fileURLWithPath: "/tmp/autocut-short.mov"),
            duration: shortDuration,
            displayName: "short.mov"
        )
        let catalog = try MediaCatalog(assets: fixture.catalog.assets + [short])
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            mustInclude: [short.id]
        )

        #expect(throws: EditPlanError.self) {
            _ = try BeatMontagePlanner().candidates(
                brief: brief,
                beats: beats,
                catalog: catalog
            )
        }
    }

    @Test("more pinned assets than available slots is rejected")
    func tooManyPinnedAssets() throws {
        let fixture = try AutoEditFixtures.catalog(assetCount: 40)
        let beats = try AutoEditFixtures.beats()
        let brief = try AutoEditFixtures.brief(
            musicID: fixture.musicID,
            seconds: 1.5,
            mustInclude: Array(fixture.visualIDs.prefix(20))
        )

        #expect(throws: EditPlanError.self) {
            _ = try BeatMontagePlanner().candidates(
                brief: brief,
                beats: beats,
                catalog: fixture.catalog
            )
        }
    }
}
