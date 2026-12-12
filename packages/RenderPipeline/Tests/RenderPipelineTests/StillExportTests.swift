import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import TimelineCore
@testable import RenderPipeline

private func makePNG(
    at url: URL,
    width: Int,
    height: Int,
    draw: (CGContext) -> Void
) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    context.clear(CGRect(x: 0, y: 0, width: width, height: height))
    draw(context)
    guard
        let image = context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        )
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown)
    }
}

private func transitionPlan(
    redID: AssetID,
    blueID: AssetID
) throws -> CompositionPlan {
    let first = try Clip(
        assetID: redID,
        sourceKind: .image,
        sourceRange: try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        ),
        destRange: try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        ),
        transitionOut: try Transition(
            kind: .crossDissolve,
            duration: RationalTime(num: 2, den: 5)
        )
    )
    let second = try Clip(
        assetID: blueID,
        sourceKind: .image,
        sourceRange: try TimeRange(
            start: .zero,
            end: RationalTime(num: 1, den: 1)
        ),
        destRange: try TimeRange(
            start: RationalTime(num: 1, den: 1),
            end: RationalTime(num: 2, den: 1)
        )
    )
    return try CompositionPlan.make(
        sequence: try Sequence(
            name: "Still transition",
            tracks: [try Track(kind: .video, clips: [first, second])]
        )
    )
}

private func stillPlan(
    assetID: AssetID,
    sourceKind: ClipSourceKind,
    text: ClipText? = nil
) throws -> CompositionPlan {
    let range = try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 1)
    )
    let clip = try Clip(
        assetID: assetID,
        sourceKind: sourceKind,
        text: text,
        sourceRange: range,
        destRange: range
    )
    let track = try Track(kind: .video, clips: [clip])
    return try CompositionPlan.make(
        sequence: try Sequence(name: "Still", tracks: [track])
    )
}

private func exportStill(
    plan: CompositionPlan,
    assets: [AssetID: URL],
    outputURL: URL
) async throws {
    let settings = try ExportSettings(
        codec: .h264,
        width: 160,
        height: 120,
        frameRate: RationalTime(num: 10, den: 1),
        outputURL: outputURL
    )
    _ = try await SequenceExporter().export(
        plan: plan,
        assets: assets,
        settings: settings
    )
}

private func exportedMaxLuma(url: URL) async throws -> Int {
    let asset = AVURLAsset(url: url)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let result = try await generator.image(
        at: CMTime(seconds: 0.2, preferredTimescale: 600)
    )
    let image = CIImage(cgImage: result.image)
    let width = result.image.width
    let height = result.image.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    CIContext(options: [.workingColorSpace: NSNull()]).render(
        image,
        toBitmap: &pixels,
        rowBytes: width * 4,
        bounds: CGRect(x: 0, y: 0, width: width, height: height),
        format: .RGBA8,
        colorSpace: CGColorSpaceCreateDeviceRGB()
    )
    var maximum = 0
    for index in stride(from: 0, to: pixels.count, by: 4) {
        maximum = max(maximum, Int(pixels[index]))
        maximum = max(maximum, Int(pixels[index + 1]))
        maximum = max(maximum, Int(pixels[index + 2]))
    }
    return maximum
}

@Suite("Still image and text export")
struct StillExportTests {
    @Test("a photo-only timeline renders through the compositor")
    @MainActor
    func exportsImageOnly() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-image-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("red.png")
        try makePNG(at: imageURL, width: 160, height: 120) { context in
            context.setFillColor(
                CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            )
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        }
        let assetID = AssetID()
        let plan = try stillPlan(assetID: assetID, sourceKind: .image)
        let outputURL = directory.appendingPathComponent("image.mp4")

        try await exportStill(
            plan: plan,
            assets: [assetID: imageURL],
            outputURL: outputURL
        )
        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 60
        )
        expectNear(center.red, 255, "image red")
        expectNear(center.green, 0, "image green")
    }

    @Test("transparent PNG keeps alpha instead of turning black")
    @MainActor
    func exportsTransparentPNG() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-alpha-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("alpha.png")
        try makePNG(at: imageURL, width: 160, height: 120) { context in
            context.setFillColor(
                CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            )
            context.fill(CGRect(x: 40, y: 30, width: 80, height: 60))
        }
        let assetID = AssetID()
        let plan = try stillPlan(assetID: assetID, sourceKind: .image)
        let outputURL = directory.appendingPathComponent("alpha.mp4")

        try await exportStill(
            plan: plan,
            assets: [assetID: imageURL],
            outputURL: outputURL
        )
        let corner = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 5,
            row: 5
        )
        expectNear(corner.red, 0, "transparent corner")
        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 60
        )
        expectNear(center.red, 255, "opaque center")
    }

    @Test("still images keep their vertical orientation")
    @MainActor
    func imageOrientation() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-orient-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageURL = directory.appendingPathComponent("orient.png")
        try makePNG(at: imageURL, width: 160, height: 120) { context in
            context.setFillColor(
                CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
            )
            context.fill(CGRect(x: 0, y: 60, width: 160, height: 60))
            context.setFillColor(
                CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
            )
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 60))
        }
        let assetID = AssetID()
        let plan = try stillPlan(assetID: assetID, sourceKind: .image)
        let outputURL = directory.appendingPathComponent("orient.mp4")

        try await exportStill(
            plan: plan,
            assets: [assetID: imageURL],
            outputURL: outputURL
        )
        let top = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 10
        )
        let bottom = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 110
        )
        expectNear(top.blue, 255, "top blue")
        expectNear(bottom.red, 255, "bottom red")
    }

    @Test("still images cross-dissolve at a cut")
    @MainActor
    func stillTransition() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-still-transition-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let redURL = directory.appendingPathComponent("red.png")
        let blueURL = directory.appendingPathComponent("blue.png")
        try makePNG(at: redURL, width: 160, height: 120) { context in
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        }
        try makePNG(at: blueURL, width: 160, height: 120) { context in
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
        }
        let redID = AssetID()
        let blueID = AssetID()
        let plan = try transitionPlan(redID: redID, blueID: blueID)
        let outputURL = directory.appendingPathComponent("transition.mp4")
        try await exportStill(
            plan: plan,
            assets: [redID: redURL, blueID: blueURL],
            outputURL: outputURL
        )
        let middle = try await exportedColor(
            url: outputURL,
            seconds: 1.2,
            column: 80,
            row: 60
        )
        expectNear(middle.red, 128, tolerance: 45, "dissolve red")
        expectNear(middle.blue, 128, tolerance: 45, "dissolve blue")
    }

    @Test("editable text rasterizes and exports")
    @MainActor
    func exportsText() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-text-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let text = try ClipText(
            content: "MMMM",
            fontSize: 0.4,
            color: .white
        )
        let assetID = AssetID()
        let plan = try stillPlan(
            assetID: assetID,
            sourceKind: .text,
            text: text
        )
        let outputURL = directory.appendingPathComponent("text.mp4")

        try await exportStill(
            plan: plan,
            assets: [:],
            outputURL: outputURL
        )
        let maximum = try await exportedMaxLuma(url: outputURL)
        #expect(maximum > 100, "text should produce bright pixels")
    }
}
