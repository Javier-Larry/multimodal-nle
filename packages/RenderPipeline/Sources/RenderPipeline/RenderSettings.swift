import Foundation
import TimelineCore

/// Output size and frame rate shared by preview and export.
public struct RenderSettings: Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime

    public init(
        width: Int,
        height: Int,
        frameRate: RationalTime
    ) throws(RenderPipelineError) {
        guard width > 0, height > 0, width.isMultiple(of: 2), height.isMultiple(of: 2) else {
            throw .invalidRenderSettings
        }
        guard frameRate > .zero else {
            throw .invalidRenderSettings
        }
        self.width = width
        self.height = height
        self.frameRate = frameRate
    }

    init(validatedWidth width: Int, height: Int, frameRate: RationalTime) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
    }

    public static let previewHD = RenderSettings(
        validatedWidth: 1920,
        height: 1080,
        frameRate: ExportPreset.defaultFrameRate
    )

    public var frameDuration: RationalTime {
        do {
            return try RationalTime(num: frameRate.den, den: frameRate.num)
        } catch {
            preconditionFailure("A validated frame rate always has a duration")
        }
    }
}
