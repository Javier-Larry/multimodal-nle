import AVFoundation
import CoreVideo
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

public enum ExportProbeError: Error, Equatable, Sendable {
    case unreadable(URL)
    case noVideoTrack(URL)
}

/// Post-export technical gate: duration, dimensions, and sampled luma.
///
/// This is the only step that decodes rendered frames. It runs on the winning
/// candidate only, so candidate search stays cheap.
public struct ExportProbeResult: Codable, Hashable, Sendable {
    public let duration: RationalTime?
    public let width: Int
    public let height: Int
    public let sampleLuma: [Double]
    public let issues: [String]

    public init(
        duration: RationalTime?,
        width: Int,
        height: Int,
        sampleLuma: [Double],
        issues: [String]
    ) {
        self.duration = duration
        self.width = width
        self.height = height
        self.sampleLuma = sampleLuma
        self.issues = issues
    }

    public var passed: Bool {
        issues.isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case duration
        case width
        case height
        case sampleLuma = "sample_luma"
        case issues
    }
}

public enum ExportProbe {
    struct MediaInfo {
        let duration: RationalTime?
        let width: Int
        let height: Int
    }

    @MainActor
    public static func probe(
        url: URL,
        expectedDuration: RationalTime,
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: RenderSettings
    ) async throws -> ExportProbeResult {
        let media = try await inspect(url: url)
        var issues = dimensionIssues(media: media, settings: settings)
        let expectedSeconds = EditTime.seconds(expectedDuration)
        if let duration = media.duration {
            let difference = abs(EditTime.seconds(duration) - expectedSeconds)
            if difference > 0.15 {
                issues.append(
                    String(
                        format: "duration %.2fs differs from target %.2fs",
                        EditTime.seconds(duration),
                        expectedSeconds
                    )
                )
            }
        } else {
            issues.append("export has no readable duration")
        }
        let sampled = await sampleLuma(
            plan: plan,
            assets: assets,
            settings: settings,
            expectedSeconds: expectedSeconds
        )
        issues.append(contentsOf: sampled.issues)
        if let peak = sampled.values.max(), peak < 0.02 {
            issues.append("sampled frames are black")
        }
        return ExportProbeResult(
            duration: media.duration,
            width: media.width,
            height: media.height,
            sampleLuma: sampled.values,
            issues: issues
        )
    }

    private static func inspect(url: URL) async throws -> MediaInfo {
        let asset = AVURLAsset(url: url)
        let tracks: [AVAssetTrack]
        let durationTime: CMTime
        do {
            tracks = try await asset.loadTracks(withMediaType: .video)
            durationTime = try await asset.load(.duration)
        } catch {
            throw ExportProbeError.unreadable(url)
        }
        guard let track = tracks.first else {
            throw ExportProbeError.noVideoTrack(url)
        }
        let naturalSize = try await track.load(.naturalSize)
        let seconds = CMTimeGetSeconds(durationTime)
        let duration = seconds.isFinite && seconds > 0
            ? EditTime.time(seconds: seconds, denominator: 600)
            : nil
        return MediaInfo(
            duration: duration,
            width: Int(naturalSize.width.rounded()),
            height: Int(naturalSize.height.rounded())
        )
    }

    private static func dimensionIssues(
        media: MediaInfo,
        settings: RenderSettings
    ) -> [String] {
        guard media.width != settings.width || media.height != settings.height else {
            return []
        }
        return [
            "dimensions \(media.width)x\(media.height) "
                + "differ from \(settings.width)x\(settings.height)"
        ]
    }

    @MainActor
    private static func sampleLuma(
        plan: CompositionPlan,
        assets: [AssetID: URL],
        settings: RenderSettings,
        expectedSeconds: Double
    ) async -> (values: [Double], issues: [String]) {
        var values: [Double] = []
        var issues: [String] = []
        let sampler = FrameSampler()
        for fraction in [0.1, 0.5, 0.9] {
            guard let time = EditTime.time(
                seconds: expectedSeconds * fraction,
                denominator: 600
            ) else {
                continue
            }
            do {
                let buffer = try await sampler.bgraFrame(
                    plan: plan,
                    assets: assets,
                    settings: settings,
                    at: time
                )
                values.append(meanLuma(of: buffer))
            } catch {
                issues.append("frame sample at \(fraction) failed")
            }
        }
        return (values, issues)
    }

    static func meanLuma(of buffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 0, height > 0, bytesPerRow > 0 else { return 0 }
        let columnStep = max(1, width / 64)
        let rowStep = max(1, height / 64)
        var sum = 0.0
        var count = 0
        for row in stride(from: 0, to: height, by: rowStep) {
            let pointer = base
                .advanced(by: row * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for column in stride(from: 0, to: width, by: columnStep) {
                let offset = column * 4
                let blue = Double(pointer[offset])
                let green = Double(pointer[offset + 1])
                let red = Double(pointer[offset + 2])
                sum += (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
                count += 1
            }
        }
        return count > 0 ? sum / Double(count) : 0
    }
}
