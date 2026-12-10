import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func colorRange() throws -> TimeRange {
    try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 2)
    )
}

private func leftHalfMask() throws -> ClipMask {
    try ClipMask(
        points: [
            try MaskPoint(x: 0, y: 0),
            try MaskPoint(x: 0.5, y: 0),
            try MaskPoint(x: 0.5, y: 1),
            try MaskPoint(x: 0, y: 1)
        ]
    )
}

private func colorClip(
    assetID: AssetID,
    chromaKey: ClipChromaKey? = nil,
    masks: [ClipMask] = [],
    color: ClipColorGrade = .identity,
    lut: ClipLUT? = nil
) throws -> Clip {
    try Clip(
        assetID: assetID,
        sourceRange: colorRange(),
        destRange: colorRange(),
        color: color,
        lut: lut,
        chromaKey: chromaKey,
        masks: masks
    )
}

private func zeroCube() -> String {
    var lines = ["LUT_3D_SIZE 2"]
    for _ in 0..<(2 * 2 * 2) {
        lines.append("0 0 0")
    }
    return lines.joined(separator: "\n")
}

@Suite("Color export")
struct ColorExportTests {
    @Test("a green screen composites over the lower track")
    @MainActor
    func exportsChromaKey() async throws {
        let directory = try makeColorDirectory("key")
        defer { try? FileManager.default.removeItem(at: directory) }
        let foregroundURL = directory.appendingPathComponent("foreground.mov")
        let backgroundURL = directory.appendingPathComponent("background.mov")
        try await TestMediaFactory.makeGreenScreenVideo(at: foregroundURL)
        try await TestMediaFactory.makeSolidVideo(
            at: backgroundURL,
            color: .blue
        )

        let foregroundAsset = AssetID()
        let backgroundAsset = AssetID()
        let foreground = try colorClip(
            assetID: foregroundAsset,
            chromaKey: try ClipChromaKey(
                keyColor: .green,
                tolerance: 0.2,
                softness: 0.1,
                spill: 0.8
            )
        )
        let background = try colorClip(assetID: backgroundAsset)
        let outputURL = directory.appendingPathComponent("key.mp4")

        try await exportColor(
            tracks: [
                try Track(kind: .video, clips: [foreground]),
                try Track(kind: .video, clips: [background])
            ],
            assets: [
                foregroundAsset: foregroundURL,
                backgroundAsset: backgroundURL
            ],
            outputURL: outputURL
        )

        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 60
        )
        expectNear(center.red, 240, "keyed foreground red")
        expectNear(center.green, 30, "keyed foreground green")

        // The green frame corner must reveal the blue track underneath.
        let corner = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 10,
            row: 10
        )
        expectNear(corner.blue, 255, "keyed background blue")
        expectNear(corner.green, 0, "keyed green removed")
    }

    @Test("a polygon mask clips the upper track")
    @MainActor
    func exportsMask() async throws {
        let directory = try makeColorDirectory("mask")
        defer { try? FileManager.default.removeItem(at: directory) }
        let foregroundURL = directory.appendingPathComponent("foreground.mov")
        let backgroundURL = directory.appendingPathComponent("background.mov")
        try await TestMediaFactory.makeSolidVideo(
            at: foregroundURL,
            color: .red
        )
        try await TestMediaFactory.makeSolidVideo(
            at: backgroundURL,
            color: .blue
        )

        let foregroundAsset = AssetID()
        let backgroundAsset = AssetID()
        let foreground = try colorClip(
            assetID: foregroundAsset,
            masks: [try leftHalfMask()]
        )
        let outputURL = directory.appendingPathComponent("mask.mp4")

        try await exportColor(
            tracks: [
                try Track(kind: .video, clips: [foreground]),
                try Track(
                    kind: .video,
                    clips: [try colorClip(assetID: backgroundAsset)]
                )
            ],
            assets: [
                foregroundAsset: foregroundURL,
                backgroundAsset: backgroundURL
            ],
            outputURL: outputURL
        )

        let inside = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 20,
            row: 60
        )
        expectNear(inside.red, 255, "masked foreground")
        let outside = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 140,
            row: 60
        )
        expectNear(outside.blue, 255, "mask reveals background")
    }

    @Test("a color grade changes exported pixels")
    @MainActor
    func exportsGrade() async throws {
        let directory = try makeColorDirectory("grade")
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(at: sourceURL, color: .red)
        let asset = AssetID()
        let clip = try colorClip(
            assetID: asset,
            color: try ClipColorGrade(saturation: 0)
        )
        let outputURL = directory.appendingPathComponent("grade.mp4")

        try await exportColor(
            tracks: [try Track(kind: .video, clips: [clip])],
            assets: [asset: sourceURL],
            outputURL: outputURL
        )

        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 60
        )
        expectNear(center.red, 54, "graded luma")
        expectNear(center.green, 54, "graded luma")
        expectNear(center.blue, 54, "graded luma")
    }

    @Test("a .cube LUT loads from disk during export")
    @MainActor
    func exportsLUT() async throws {
        let directory = try makeColorDirectory("lut")
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.mov")
        try await TestMediaFactory.makeSolidVideo(
            at: sourceURL,
            color: TestMediaColor(red: 255, green: 255, blue: 255)
        )
        let lutURL = directory.appendingPathComponent("zero.cube")
        try zeroCube().write(to: lutURL, atomically: true, encoding: .utf8)

        let asset = AssetID()
        let clip = try colorClip(
            assetID: asset,
            lut: try ClipLUT(path: lutURL.path, gridSize: 2)
        )
        let outputURL = directory.appendingPathComponent("lut.mp4")

        try await exportColor(
            tracks: [try Track(kind: .video, clips: [clip])],
            assets: [asset: sourceURL],
            outputURL: outputURL
        )

        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 60
        )
        expectNear(center.red, 0, "LUT output")
        expectNear(center.green, 0, "LUT output")
        expectNear(center.blue, 0, "LUT output")
    }

    private func makeColorDirectory(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-color-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    @MainActor
    private func exportColor(
        tracks: [Track],
        assets: [AssetID: URL],
        outputURL: URL
    ) async throws {
        let sequence = try Sequence(name: "Color", tracks: tracks)
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )
        _ = try await SequenceExporter().export(
            plan: try CompositionPlan.make(sequence: sequence),
            assets: assets,
            settings: settings
        )
    }
}
