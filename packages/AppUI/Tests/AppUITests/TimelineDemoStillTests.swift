import AppKit
import Foundation
import Testing
import TimelineCore
@testable import AppUI

@MainActor
struct TimelineDemoStillTests {
    @Test("text clips are editable and can extend to any duration")
    func textClip() throws {
        let model = TimelineDemoModel()
        model.addTextClip(try ClipText(content: "你好"))
        let clip = try #require(model.selectedClip)
        #expect(clip.sourceKind == .text)
        #expect(clip.text?.content == "你好")
        #expect(clip.destRange.duration == (try RationalTime(num: 3, den: 1)))

        model.trimSelectedClip(edge: .trailing, to: 7)
        let extended = try #require(model.selectedClip)
        #expect(extended.destRange.duration == (try RationalTime(num: 7, den: 1)))
        #expect(extended.sourceRange == extended.destRange)

        model.updateSelectedText(try ClipText(content: "再见"))
        #expect(model.selectedClip?.text?.content == "再见")
        #expect(model.canUndo)

        model.trimSelectedClip(edge: .trailing, to: 70)
        #expect(model.selectedClip?.destRange.duration == (try RationalTime(num: 70, den: 1)))
        #expect(model.timelineDuration >= 70)
    }

    @Test("image import creates a still clip with a 3 second default")
    func imageImport() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-ui-image-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sticker.png")
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 8,
                pixelsHigh: 8,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)

        let model = TimelineDemoModel()
        model.importImage(from: url)

        let clip = try #require(model.selectedClip)
        #expect(clip.sourceKind == .image)
        #expect(clip.destRange.duration == (try RationalTime(num: 3, den: 1)))
        #expect(model.assetKinds[clip.assetID] == .image)
        #expect(model.assetURLs[clip.assetID] == url)
    }

    @Test("stickers use the same still-image path")
    func sticker() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-ui-sticker-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sticker.png")
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 6,
                pixelsHigh: 6,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)

        let model = TimelineDemoModel()
        model.addSticker(from: url)

        #expect(model.selectedClip?.sourceKind == .image)
        #expect(model.inspectorTab == .basic)
    }
}

@MainActor
struct StickerCatalogTests {
    @Test("bundled stickers are visible to the app")
    func stickersBundled() {
        #expect(StickerCatalog.urls.count > 50)
    }
}
