import EditTools
import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Typewriter titles")
struct TypewriterTests {
    @Test("two lines compile into separate character tracks")
    func multiline() throws {
        let range = try TimeRange(
            start: .zero,
            end: RationalTime(num: 2, den: 1)
        )
        let text = TemplateTextClip(
            content: "第一行\n第二行",
            destRange: range,
            role: .title,
            positionY: 0,
            entrance: .typewriter
        )
        let plan = TemplatePlan(
            title: "多行标题",
            template: .review,
            speech: [],
            overlays: [],
            texts: [text],
            musicAssetID: nil,
            totalDuration: range.duration,
            warnings: []
        )
        let compiled = try TemplateCompiler.compile(
            plan: plan,
            catalog: try MediaCatalog(assets: []),
            frameRate: try RationalTime(num: 30, den: 1)
        )
        let tracks = compiled.sequence.tracks.filter {
            $0.name.contains("typewriter")
        }
        #expect(tracks.count == 6)
        let positions = Set(
            tracks.compactMap { $0.clips.first?.transform.positionY }
        )
        #expect(positions.count == 2)
        #expect(tracks.allSatisfy { $0.clips.first?.sourceKind == .text })
    }
}
