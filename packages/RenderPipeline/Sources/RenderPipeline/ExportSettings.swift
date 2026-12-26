import AVFoundation
import Foundation
import TimelineCore

/// Failures that can happen before or during a timeline export.
public enum ExportError: Error, Equatable, Sendable {
    case invalidDimensions(width: Int, height: Int)
    case invalidFrameRate
    case emptyTimeline
    case unsupportedCodec(ExportCodec)
    case outputUnavailable(URL)
    case exportFailed(String)
    case cancelled
}

/// Container/codec choices supported by the AVFoundation fast path.
public enum ExportCodec: String, CaseIterable, Hashable, Sendable, Codable {
    case h264
    case hevc
    case proRes422
    case proRes4444

    public var fileExtension: String {
        switch self {
        case .h264, .hevc:
            "mp4"
        case .proRes422, .proRes4444:
            "mov"
        }
    }

    var presetName: String {
        switch self {
        case .h264:
            AVAssetExportPresetHighestQuality
        case .hevc:
            AVAssetExportPresetHEVCHighestQuality
        case .proRes422:
            AVAssetExportPresetAppleProRes422LPCM
        case .proRes4444:
            AVAssetExportPresetAppleProRes4444LPCM
        }
    }

    var fileType: AVFileType {
        switch self {
        case .h264, .hevc:
            .mp4
        case .proRes422, .proRes4444:
            .mov
        }
    }
}

/// Everything the exporter needs except the timeline itself.
public struct ExportSettings: Hashable, Sendable {
    public let codec: ExportCodec
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime
    public let outputURL: URL

    /// Dimensions must be positive and even; H.264/HEVC reject odd sizes.
    public init(
        codec: ExportCodec,
        width: Int,
        height: Int,
        frameRate: RationalTime,
        outputURL: URL
    ) throws(ExportError) {
        guard width > 0, height > 0, width.isMultiple(of: 2), height.isMultiple(of: 2) else {
            throw .invalidDimensions(width: width, height: height)
        }
        guard frameRate > .zero else {
            throw .invalidFrameRate
        }
        self.codec = codec
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.outputURL = outputURL
    }

    public var renderSettings: RenderSettings {
        RenderSettings(
            validatedWidth: width,
            height: height,
            frameRate: frameRate
        )
    }
}

/// Platform-shaped presets. They only fix container, size, and default frame
/// rate; bitrate control arrives with the writer-based exporter.
public enum ExportPreset: String, CaseIterable, Codable, Hashable, Sendable {
    case douyinVertical
    case xiaohongshu
    case youtube
    case bilibili
    case wechatChannels
    case proResArchive

    public var codec: ExportCodec {
        switch self {
        case .proResArchive:
            .proRes422
        default:
            .h264
        }
    }

    public var width: Int {
        switch self {
        case .douyinVertical, .wechatChannels:
            1080
        case .xiaohongshu:
            1080
        case .youtube, .bilibili, .proResArchive:
            1920
        }
    }

    public var height: Int {
        switch self {
        case .douyinVertical, .wechatChannels:
            1920
        case .xiaohongshu:
            1440
        case .youtube, .bilibili, .proResArchive:
            1080
        }
    }

    /// Fallback when the caller has no project frame rate.
    public static let defaultFrameRate: RationalTime = {
        guard let value = try? RationalTime(num: 30, den: 1) else {
            preconditionFailure("30/1 is always a valid frame rate")
        }
        return value
    }()

    public func settings(
        outputURL: URL,
        frameRate: RationalTime? = nil
    ) throws(ExportError) -> ExportSettings {
        try ExportSettings(
            codec: codec,
            width: width,
            height: height,
            frameRate: frameRate ?? Self.defaultFrameRate,
            outputURL: outputURL
        )
    }
}

/// What an export produced.
public struct ExportResult: Hashable, Sendable {
    public let url: URL
    public let codec: ExportCodec
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime
    public let duration: RationalTime
    public let fileSize: Int64
    /// EBU R128 measurement of the written file, when it has an audio track.
    public let loudness: LoudnessReport?
}
