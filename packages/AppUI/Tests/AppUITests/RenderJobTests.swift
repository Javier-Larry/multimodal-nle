import Foundation
import RenderPipeline
import Testing
@testable import AppUI

@Suite("Render jobs")
struct RenderJobTests {
    @Test("jobs persist and interrupted exports become failures")
    func persistence() {
        let suiteName = "render-jobs-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return
        }
        defaults.removePersistentDomain(forName: suiteName)
        let store = RenderJobStore(defaults: defaults)
        #expect(store.load().isEmpty)
        let done = RenderJob(
            name: "done.mp4",
            url: URL(fileURLWithPath: "/tmp/done.mp4"),
            preset: .bilibili,
            status: .done,
            progress: 1
        )
        let interrupted = RenderJob(
            name: "lost.mp4",
            url: URL(fileURLWithPath: "/tmp/lost.mp4"),
            preset: .youtube,
            status: .exporting,
            progress: 0.4
        )
        store.save([done, interrupted])
        let loaded = store.load()
        #expect(loaded.count == 2)
        #expect(loaded[0].status == .done)
        #expect(loaded[0].preset == .bilibili)
        #expect(loaded[1].status == .failed)
        #expect(loaded[1].message == "上次导出被中断。")
        defaults.removePersistentDomain(forName: suiteName)
    }
}
