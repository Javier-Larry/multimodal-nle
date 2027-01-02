import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import TimelineCore

/// Transfer function used for HDR delivery.
public enum HDRTransferFunction: String, CaseIterable, Hashable, Sendable {
    /// Hybrid Log-Gamma, ITU-R BT.2100 / ARIB STD-B67. SDR white maps to 75% signal.
    case hlg
    /// Perceptual Quantizer, SMPTE ST 2084 / ITU-R BT.2100. SDR white maps to 100 nits.
    case pq // swiftlint:disable:this identifier_name

    /// Transfer function tag for `AVVideoColorPropertiesKey`.
    public var videoTransferFunction: String {
        switch self {
        case .hlg:
            AVVideoTransferFunction_ITU_R_2100_HLG
        case .pq:
            AVVideoTransferFunction_SMPTE_ST_2084_PQ
        }
    }

    /// Transfer function tag written onto every pixel buffer handed to the encoder.
    public var coreVideoTransferFunction: CFString {
        switch self {
        case .hlg:
            kCVImageBufferTransferFunction_ITU_R_2100_HLG
        case .pq:
            kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ
        }
    }
}

/// File container for HDR export.
public enum HDRContainer: String, CaseIterable, Hashable, Sendable {
    case mov
    case mp4

    public var fileType: AVFileType {
        switch self {
        case .mov:
            .mov
        case .mp4:
            .mp4
        }
    }
}

/// Errors thrown while validating settings or exporting an HDR timeline.
public enum HDRExportError: Error, Equatable, LocalizedError, Sendable {
    case invalidDimensions(width: Int, height: Int)
    case invalidFrameRate
    case invalidBitRate
    case unsupportedContainer(String)
    case outputExtensionMismatch(container: HDRContainer, pathExtension: String)
    case outputUnavailable(URL)
    case emptyTimeline
    case buildFailed(RenderPipelineError)
    case pixelBufferUnavailable
    case encoderUnavailable
    case cancelled
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidDimensions(width, height):
            "HDR export requires positive even dimensions; got \(width)x\(height)."
        case .invalidFrameRate:
            "HDR export requires a positive finite frame rate."
        case .invalidBitRate:
            "HDR export average bit rate is outside the supported range."
        case let .unsupportedContainer(pathExtension):
            "HDR export supports .mov or .mp4 output; got '.\(pathExtension)'."
        case let .outputExtensionMismatch(container, pathExtension):
            "Output path extension '.\(pathExtension)' does not match container '\(container.rawValue)'."
        case let .outputUnavailable(url):
            "Cannot write HDR output to \(url.path)."
        case .emptyTimeline:
            "Cannot export an HDR timeline without video tracks."
        case let .buildFailed(error):
            "Could not build the HDR composition: \(error)."
        case .pixelBufferUnavailable:
            "A video frame could not be read or converted to 10-bit 4:2:0."
        case .encoderUnavailable:
            "The HEVC 10-bit encoder is unavailable on this system."
        case .cancelled:
            "HDR export was cancelled."
        case let .exportFailed(message):
            "HDR export failed: \(message)"
        }
    }
}

/// Everything needed to encode a `CompositionPlan` as 10-bit HEVC HDR.
///
/// The pipeline treats the 8-bit sRGB-like BGRA working frames rendered by
/// `MetalVideoCompositor` as reference SDR white and encodes them with the
/// selected transfer function (HLG at 75% signal, PQ at 100 nits) in BT.2020.
public struct HDREncodeSettings: Hashable, Sendable {
    public static let minimumBitRate = 100_000
    public static let maximumBitRate = 500_000_000
    public static let defaultFrameRate: RationalTime = {
        guard let value = try? RationalTime(num: 30, den: 1) else {
            preconditionFailure("30/1 is always a valid frame rate")
        }
        return value
    }()

    public let transferFunction: HDRTransferFunction
    public let container: HDRContainer
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime
    public let outputURL: URL
    public let averageBitRate: Int
    public let includesAudio: Bool

    /// Creates validated HDR encode settings.
    ///
    /// When `container` is omitted it is inferred from `outputURL`'s extension.
    /// When `averageBitRate` is omitted a conservative bitrate for the
    /// resolution and frame rate is used.
    public init(
        transferFunction: HDRTransferFunction,
        container: HDRContainer? = nil,
        width: Int,
        height: Int,
        frameRate: RationalTime = HDREncodeSettings.defaultFrameRate,
        outputURL: URL,
        averageBitRate: Int? = nil,
        includesAudio: Bool = true
    ) throws {
        let pathExtension = outputURL.pathExtension.lowercased()
        let resolvedContainer: HDRContainer
        if let container {
            guard pathExtension == container.rawValue else {
                throw HDRExportError.outputExtensionMismatch(
                    container: container,
                    pathExtension: pathExtension
                )
            }
            resolvedContainer = container
        } else {
            guard let inferred = HDRContainer(rawValue: pathExtension) else {
                throw HDRExportError.unsupportedContainer(pathExtension)
            }
            resolvedContainer = inferred
        }
        guard width > 0, height > 0, width.isMultiple(of: 2), height.isMultiple(of: 2) else {
            throw HDRExportError.invalidDimensions(width: width, height: height)
        }
        guard frameRate > .zero, frameRate.num > 0, frameRate.den > 0,
              frameRate.num <= Int64(Int32.max) else {
            throw HDRExportError.invalidFrameRate
        }
        let resolvedBitRate = averageBitRate ?? Self.defaultBitRate(
            width: width,
            height: height,
            frameRate: frameRate
        )
        guard resolvedBitRate >= Self.minimumBitRate,
              resolvedBitRate <= Self.maximumBitRate else {
            throw HDRExportError.invalidBitRate
        }
        self.transferFunction = transferFunction
        self.container = resolvedContainer
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.outputURL = outputURL
        self.averageBitRate = resolvedBitRate
        self.includesAudio = includesAudio
    }

    /// Frame duration derived from `frameRate`, e.g. 1/30 s at 30 fps.
    public var frameDuration: CMTime {
        CMTime(value: CMTimeValue(frameRate.den), timescale: CMTimeScale(frameRate.num))
    }

    /// Number of frames the video composition will emit for a timeline of `duration`.
    public func frameCount(for duration: RationalTime) -> Int {
        let seconds = Double(duration.num) / Double(duration.den)
        let fps = Double(frameRate.num) / Double(frameRate.den)
        return max(1, Int(ceil(seconds * fps - 1e-9)))
    }

    private static func defaultBitRate(width: Int, height: Int, frameRate: RationalTime) -> Int {
        let fps = Double(frameRate.num) / Double(frameRate.den)
        let estimate = Double(width) * Double(height) * fps * 0.1
        return max(1_000_000, Int(estimate.rounded()))
    }
}

/// Outcome of a completed HDR export.
public struct HDRExportResult: Hashable, Sendable {
    public let outputURL: URL
    public let duration: RationalTime
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime
    public let transferFunction: HDRTransferFunction
    public let container: HDRContainer
    public let frameCount: Int
    public let fileSize: Int64
    public let includesAudio: Bool
}
