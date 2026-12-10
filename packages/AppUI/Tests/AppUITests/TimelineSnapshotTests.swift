import AppKit
import Testing
@testable import AppUI

@MainActor
struct TimelineSnapshotTests {
    @Test("the custom timeline draws a non-empty frame offscreen")
    func rendersCanvas() throws {
        let model = TimelineDemoModel()
        model.timelineZoom = 24
        let view = TimelineCanvasNSView(
            frame: CGRect(x: 0, y: 0, width: 1280, height: 320)
        )
        view.sync(with: model)

        let rep = try #require(
            view.bitmapImageRepForCachingDisplay(in: view.bounds)
        )
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try #require(
            rep.representation(using: .png, properties: [:])
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-timeline-snapshot.png")
        try png.write(to: url)
        print("timeline snapshot: \(url.path)")
        #expect(png.count > 2_000)
    }
}
