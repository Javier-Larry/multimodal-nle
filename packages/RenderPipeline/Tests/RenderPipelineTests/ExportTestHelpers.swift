import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import Testing
import TimelineCore
@testable import RenderPipeline

func exportHalfSecond() throws -> TimeRange {
    try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 2)
    )
}

func exportGapPlan(assetID: AssetID) throws -> CompositionPlan {
    let quarter = try TimeRange(
        start: .zero,
        end: RationalTime(num: 1, den: 4)
    )
    let clips = [
        try Clip(assetID: assetID, sourceRange: quarter, destRange: quarter),
        try Clip(
            assetID: assetID,
            sourceRange: quarter,
            destRange: try TimeRange(
                start: RationalTime(num: 1, den: 2),
                end: RationalTime(num: 3, den: 4)
            )
        )
    ]
    let track = try Track(kind: .video, clips: clips)
    return try CompositionPlan.make(
        sequence: try Sequence(name: "Gap", tracks: [track])
    )
}

struct RGBColor {
    let red: UInt8
    let green: UInt8
    let blue: UInt8
}

func exportedColor(
    url: URL,
    seconds: Double,
    column: Int,
    row: Int
) async throws -> RGBColor {
    let asset = AVURLAsset(url: url)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    let result = try await generator.image(
        at: CMTime(seconds: seconds, preferredTimescale: 600)
    )
    let ciImage = CIImage(cgImage: result.image)
    let context = CIContext(options: [.workingColorSpace: NSNull()])
    var pixel = [UInt8](repeating: 0, count: 4)
    context.render(
        ciImage,
        toBitmap: &pixel,
        rowBytes: 4,
        bounds: CGRect(
            x: column,
            y: result.image.height - 1 - row,
            width: 1,
            height: 1
        ),
        format: .RGBA8,
        colorSpace: CGColorSpaceCreateDeviceRGB()
    )
    return RGBColor(red: pixel[0], green: pixel[1], blue: pixel[2])
}

func expectNear(
    _ value: UInt8,
    _ expected: UInt8,
    tolerance: Int = 35,
    _ label: String
) {
    #expect(
        abs(Int(value) - Int(expected)) <= tolerance,
        "\(label) \(value) != \(expected)"
    )
}
