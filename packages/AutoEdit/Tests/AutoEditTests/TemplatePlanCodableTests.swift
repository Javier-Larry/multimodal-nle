import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Template plan codable")
struct TemplatePlanCodableTests {
    @Test("older template reports decode without subtitles or ducking")
    func backwardCompatibleDecode() throws {
        let json = """
        {"title":"旧报告","template":"review","speech":[],"overlays":[],
         "texts":[],"music_asset_id":null,
         "total_duration":{"num":1,"den":1},"warnings":[]}
        """
        let plan = try JSONDecoder().decode(
            TemplatePlan.self,
            from: Data(json.utf8)
        )
        let oneSecond = try RationalTime(num: 1, den: 1)
        #expect(plan.subtitles.isEmpty)
        #expect(!plan.duckMusic)
        #expect(plan.totalDuration == oneSecond)
    }
}
