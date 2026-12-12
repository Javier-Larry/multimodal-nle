import Combine
import Foundation
import Testing
@testable import AppUI

@MainActor
struct TimelineSyncTests {
    @Test("syncing the canvas does not publish during the update pass")
    func syncDoesNotPublish() {
        let model = TimelineDemoModel()
        let view = TimelineCanvasNSView(
            frame: CGRect(x: 0, y: 0, width: 1200, height: 320)
        )
        var changes = 0
        let cancellable = model.objectWillChange.sink { _ in
            changes += 1
        }
        defer { cancellable.cancel() }

        view.sync(with: model)
        view.sync(with: model)

        #expect(changes == 0)
    }

    @Test("new project enters the editor immediately")
    func newProjectIsImmediate() {
        let model = TimelineDemoModel()
        model.isBrowsingProjects = true

        model.newProject()

        #expect(!model.isBrowsingProjects)
        #expect(model.allClips.count > 0)
    }
}
