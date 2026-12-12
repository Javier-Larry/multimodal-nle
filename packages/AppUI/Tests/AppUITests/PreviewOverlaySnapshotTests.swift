import SwiftUI
import Testing
@testable import AppUI

@MainActor
struct PreviewOverlaySnapshotTests {
    @Test("transform overlay draws handles")
    func overlay() throws {
        let model = TimelineDemoModel()
        let clip = try #require(model.selectedClip)
        let renderer = ImageRenderer(
            content: ZStack {
                Color.black
                PreviewTransformOverlay(model: model, clip: clip)
            }
            .frame(width: 900, height: 500)
            .environment(\.colorScheme, .dark)
        )
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let data = try #require(
            NSBitmapImageRep(cgImage: image).representation(
                using: .png,
                properties: [:]
            )
        )
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-preview-overlay.png")
        try data.write(to: url)
        print("overlay snapshot: \(url.path)")
        #expect(data.count > 2_000)
    }
}
