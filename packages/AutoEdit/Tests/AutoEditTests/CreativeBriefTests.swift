import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Creative brief")
struct CreativeBriefTests {
    @Test("a brief round-trips through JSON with snake case keys")
    func codableRoundTrip() throws {
        let brief = try CreativeBrief(
            title: "15 秒踩点",
            style: .cinematic,
            pacing: .moderate,
            targetDuration: try RationalTime(num: 15, den: 1),
            platform: .vertical9x16,
            maxCandidates: 3,
            seed: 9
        )
        let data = try JSONEncoder().encode(brief)
        let json = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect(json["target_duration"] != nil)
        #expect(json["max_candidates"] as? Int == 3)

        let restored = try JSONDecoder().decode(CreativeBrief.self, from: data)
        #expect(restored == brief)
        #expect(restored.platform.width == 1080)
        #expect(restored.platform.height == 1920)
    }

    @Test("invalid briefs are rejected")
    func validation() throws {
        #expect(throws: CreativeBriefError.self) {
            _ = try CreativeBrief(
                title: "zero",
                style: .vlog,
                pacing: .moderate,
                targetDuration: .zero
            )
        }
        #expect(throws: CreativeBriefError.self) {
            _ = try CreativeBrief(
                title: "candidates",
                style: .vlog,
                pacing: .moderate,
                targetDuration: try RationalTime(num: 5, den: 1),
                maxCandidates: 0
            )
        }
        let duplicated = AssetID()
        #expect(throws: CreativeBriefError.self) {
            _ = try CreativeBrief(
                title: "dupes",
                style: .vlog,
                pacing: .moderate,
                targetDuration: try RationalTime(num: 5, den: 1),
                mustInclude: [duplicated, duplicated]
            )
        }
    }

    @Test("the seeded generator is reproducible")
    func seededGenerator() {
        var first = SeededRandom(seed: 1234)
        var second = SeededRandom(seed: 1234)
        for _ in 0..<16 {
            #expect(first.next() == second.next())
        }
        var different = SeededRandom(seed: 999)
        #expect(first.next() != different.next())
    }
}
