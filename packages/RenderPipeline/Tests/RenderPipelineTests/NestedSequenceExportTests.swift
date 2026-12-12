import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import TimelineCore
@testable import RenderPipeline

@Suite("Nested sequence export")
struct NestedSequenceExportTests {
    @Test("nested stills export at the right time")
    @MainActor
    func nestedStillExports() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-nested-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = try await exportNestedStill(to: directory)

        let inside = try await exportedColor(
            url: output,
            seconds: 1.6,
            column: 80,
            row: 60
        )
        let before = try await exportedColor(
            url: output,
            seconds: 0.4,
            column: 80,
            row: 60
        )
        expectNear(inside.red, 220, tolerance: 50, "nested red")
        expectNear(inside.green, 30, tolerance: 40, "nested green")
        expectNear(before.red, 16, tolerance: 24, "lead-in black")
    }

    private func exportNestedStill(to directory: URL) async throws -> URL {
        let redURL = directory.appendingPathComponent("red.png")
        try makeRedPNG(at: redURL)
        let redID = AssetID()
        let plan = try stillPlan(redID: redID)
        let outputURL = directory.appendingPathComponent("nested.mp4")
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )
        _ = try await SequenceExporter().export(
            plan: plan,
            assets: [redID: redURL],
            settings: settings
        )
        return outputURL
    }

    private func stillPlan(redID: AssetID) throws -> CompositionPlan {
        let childID = SequenceID()
        let child = try Sequence(
            id: childID,
            name: "Child",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try Clip(
                            assetID: redID,
                            sourceKind: .image,
                            sourceRange: planSpan(0, 2),
                            destRange: planSpan(0, 2)
                        )
                    ]
                )
            ]
        )
        let parent = try Sequence(
            name: "Parent",
            tracks: [
                try Track(
                    kind: .video,
                    clips: [
                        try planNestedClip(
                            childID: childID,
                            source: planSpan(0, 2),
                            dest: planSpan(1, 3)
                        )
                    ]
                )
            ]
        )
        return try CompositionPlan.make(
            sequence: parent,
            in: try planProject(parent: parent, child: child)
        )
    }
}

private func makeRedPNG(at url: URL) throws {
    let width = 160
    let height = 120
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
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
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
