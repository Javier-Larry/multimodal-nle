import AVFoundation
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

private func layeredPlan(
    redAsset: AssetID,
    blueAsset: AssetID
) throws -> CompositionPlan {
    let top = try Clip(
        assetID: redAsset,
        sourceRange: exportHalfSecond(),
        destRange: exportHalfSecond(),
        transform: ClipTransform(scale: 0.5)
    )
    let bottom = try Clip(
        assetID: blueAsset,
        sourceRange: exportHalfSecond(),
        destRange: exportHalfSecond()
    )
    let sequence = try Sequence(
        name: "Layered",
        tracks: [
            try Track(kind: .video, clips: [top]),
            try Track(kind: .video, clips: [bottom])
        ]
    )
    return try CompositionPlan.make(sequence: sequence)
}

private func transitionPlan(
    redAsset: AssetID,
    blueAsset: AssetID
) throws -> CompositionPlan {
    let quarter = try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 4)
    )
    let transition = try Transition(
        kind: .crossDissolve,
        duration: RationalTime(num: 1, den: 4)
    )
    let first = try Clip(
        assetID: redAsset,
        sourceRange: quarter,
        destRange: quarter,
        transitionOut: transition
    )
    let second = try Clip(
        assetID: blueAsset,
        sourceRange: quarter,
        destRange: try TimeRange(
            start: RationalTime(num: 1, den: 4),
            end: RationalTime(num: 1, den: 2)
        )
    )
    let track = try Track(kind: .video, clips: [first, second])
    return try CompositionPlan.make(
        sequence: try Sequence(name: "Transition", tracks: [track])
    )
}

@Suite("Export visuals")
struct ExportVisualTests {
    @Test("the Metal compositor layers and transforms clips during export")
    @MainActor
    func exportsLayeredTransform() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-layer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let redURL = directory.appendingPathComponent("red.mov")
        let blueURL = directory.appendingPathComponent("blue.mov")
        try await TestMediaFactory.makeSolidVideo(at: redURL, color: .red)
        try await TestMediaFactory.makeSolidVideo(at: blueURL, color: .blue)
        let outputURL = directory.appendingPathComponent("layered.mp4")

        let redAsset = AssetID()
        let blueAsset = AssetID()
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )

        _ = try await SequenceExporter().export(
            plan: try layeredPlan(redAsset: redAsset, blueAsset: blueAsset),
            assets: [redAsset: redURL, blueAsset: blueURL],
            settings: settings
        )

        let center = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 80,
            row: 60
        )
        expectNear(center.red, 255, "center red")
        expectNear(center.green, 0, "center green")
        expectNear(center.blue, 0, "center blue")

        let corner = try await exportedColor(
            url: outputURL,
            seconds: 0.2,
            column: 10,
            row: 10
        )
        expectNear(corner.red, 0, "corner red")
        expectNear(corner.blue, 255, "corner blue")
    }
    @Test("a cross dissolve renders between adjacent clips")
    @MainActor
    func exportsCrossDissolve() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nle-dissolve-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: directory) }

        let redURL = directory.appendingPathComponent("red.mov")
        let blueURL = directory.appendingPathComponent("blue.mov")
        try await TestMediaFactory.makeSolidVideo(at: redURL, color: .red)
        try await TestMediaFactory.makeSolidVideo(at: blueURL, color: .blue)
        let outputURL = directory.appendingPathComponent("dissolve.mp4")

        let redAsset = AssetID()
        let blueAsset = AssetID()
        let settings = try ExportSettings(
            codec: .h264,
            width: 160,
            height: 120,
            frameRate: RationalTime(num: 10, den: 1),
            outputURL: outputURL
        )

        _ = try await SequenceExporter().export(
            plan: try transitionPlan(redAsset: redAsset, blueAsset: blueAsset),
            assets: [redAsset: redURL, blueAsset: blueURL],
            settings: settings
        )

        let before = try await exportedColor(
            url: outputURL,
            seconds: 0.1,
            column: 80,
            row: 60
        )
        expectNear(before.red, 255, "before red")
        expectNear(before.blue, 0, "before blue")

        let middle = try await exportedColor(
            url: outputURL,
            seconds: 0.4,
            column: 80,
            row: 60
        )
        #expect(middle.red > 70 && middle.red < 190)
        #expect(middle.blue > 70 && middle.blue < 190)
    }

}
