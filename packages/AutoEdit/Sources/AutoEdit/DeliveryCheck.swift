// swiftlint:disable file_length type_body_length function_body_length function_parameter_count cyclomatic_complexity
import AVFoundation
import CoreVideo
import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// One finding from an independent delivery check. Errors block a delivery;
/// warnings are reported but do not fail it.
public struct DeliveryCheckIssue: Codable, Hashable, Sendable {
    public enum Severity: String, Codable, Hashable, Sendable {
        case error
        case warning
    }

    public let severity: Severity
    public let code: String
    public let message: String

    public init(severity: Severity, code: String, message: String) {
        self.severity = severity
        self.code = code
        self.message = message
    }
}

/// Expected delivery properties. All expectations are optional; omitted ones
/// are reported but not judged.
public struct DeliveryCheckExpectations: Sendable {
    public var expectedDuration: RationalTime?
    public var expectedWidth: Int?
    public var expectedHeight: Int?
    public var expectedFrameRate: RationalTime?
    public var durationToleranceSeconds: Double = 0.15
    public var frameRateTolerance: Double = 0.75
    public var blackLumaThreshold: Double = 0.02
    /// More than this fraction of sampled frames below the luma threshold is a
    /// hard error; isolated black samples are only warnings.
    public var maximumBlackFraction: Double = 0.5
    public var freezeDifferenceThreshold: Double = 0.002
    public var requireAudio: Bool = false
    public var checkSilence: Bool = false
    public var silenceThresholdDb: Double?
    public var minimumSilenceSeconds: Double = 0.5
    public var targetLoudnessLufs: Double?
    public var loudnessToleranceLu: Double = 2.0
    public var truePeakCeilingDbtp: Double = -1.0

    public init(
        expectedDuration: RationalTime? = nil,
        expectedWidth: Int? = nil,
        expectedHeight: Int? = nil,
        expectedFrameRate: RationalTime? = nil
    ) {
        self.expectedDuration = expectedDuration
        self.expectedWidth = expectedWidth
        self.expectedHeight = expectedHeight
        self.expectedFrameRate = expectedFrameRate
    }
}

/// Result of checking a rendered file directly, independent of the timeline
/// composition that produced it.
public struct DeliveryCheckReport: Codable, Hashable, Sendable {
    public let passed: Bool
    public let issues: [DeliveryCheckIssue]
    public let durationSeconds: Double?
    public let width: Int?
    public let height: Int?
    public let frameRate: Double?
    public let videoTrackCount: Int
    public let audioTrackCount: Int
    public let sampledFrameCount: Int
    public let blackFrameCount: Int
    public let frozenTransitionCount: Int
    public let integratedLufs: Double?
    public let truePeakDbtp: Double?
    public let silenceSeconds: Double?

    public var errors: [DeliveryCheckIssue] {
        issues.filter { $0.severity == .error }
    }

    public var warnings: [DeliveryCheckIssue] {
        issues.filter { $0.severity == .warning }
    }
}

/// Independent finished-file check: stream readability, tracks, duration,
/// geometry, frame rate, black/frozen frame samples, EBU R128 loudness/true
/// peak, and optional silence detection. It never renders or mutates anything.
public enum DeliveryCheck {
    private struct SampledFrame {
        let luma: Double
        let signature: [Double]
    }

    public static func check(
        url: URL,
        expectations: DeliveryCheckExpectations = DeliveryCheckExpectations()
    ) async -> DeliveryCheckReport {
        var issues: [DeliveryCheckIssue] = []
        let asset = AVURLAsset(url: url)
        let videoTracks: [AVAssetTrack]
        let audioTracks: [AVAssetTrack]
        let durationTime: CMTime
        do {
            videoTracks = try await asset.loadTracks(withMediaType: .video)
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
            durationTime = try await asset.load(.duration)
        } catch {
            issues.append(
                DeliveryCheckIssue(
                    severity: .error,
                    code: "unreadable_media",
                    message: "文件无法读取：\(error.localizedDescription)"
                )
            )
            return DeliveryCheckReport(
                passed: false,
                issues: issues,
                durationSeconds: nil,
                width: nil,
                height: nil,
                frameRate: nil,
                videoTrackCount: 0,
                audioTrackCount: 0,
                sampledFrameCount: 0,
                blackFrameCount: 0,
                frozenTransitionCount: 0,
                integratedLufs: nil,
                truePeakDbtp: nil,
                silenceSeconds: nil
            )
        }
        let seconds = CMTimeGetSeconds(durationTime)
        let duration = seconds.isFinite && seconds > 0 ? seconds : nil
        guard let video = videoTracks.first else {
            issues.append(
                DeliveryCheckIssue(
                    severity: .error,
                    code: "no_video_track",
                    message: "导出文件没有视频轨"
                )
            )
            return DeliveryCheckReport(
                passed: false,
                issues: issues,
                durationSeconds: duration,
                width: nil,
                height: nil,
                frameRate: nil,
                videoTrackCount: 0,
                audioTrackCount: audioTracks.count,
                sampledFrameCount: 0,
                blackFrameCount: 0,
                frozenTransitionCount: 0,
                integratedLufs: nil,
                truePeakDbtp: nil,
                silenceSeconds: nil
            )
        }
        let naturalSize = try? await video.load(.naturalSize)
        let rate = try? await video.load(.nominalFrameRate)
        let width = naturalSize.map { Int($0.width.rounded()) }
        let height = naturalSize.map { Int($0.height.rounded()) }
        let frameRate = rate.map { Double($0) }
        checkTechnical(
            duration: duration,
            width: width,
            height: height,
            frameRate: frameRate,
            expectations: expectations,
            issues: &issues
        )
        if audioTracks.isEmpty {
            issues.append(
                DeliveryCheckIssue(
                    severity: expectations.requireAudio ? .error : .warning,
                    code: "no_audio_track",
                    message: "导出文件没有音频轨"
                )
            )
        }
        var sampled: [SampledFrame] = []
        do {
            sampled = try await sampleFrames(
                asset: asset,
                track: video,
                duration: duration ?? 0
            )
        } catch {
            issues.append(
                DeliveryCheckIssue(
                    severity: .error,
                    code: "frame_sampling_failed",
                    message: "无法解码采样帧：\(error.localizedDescription)"
                )
            )
        }
        let blackCount = sampled.filter {
            $0.luma < expectations.blackLumaThreshold
        }.count
        if !sampled.isEmpty {
            let fraction = Double(blackCount) / Double(sampled.count)
            if fraction > expectations.maximumBlackFraction {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .error,
                        code: "black_frames",
                        message: String(
                            format: "%.0f%% 帧为黑场（%d/%d）",
                            fraction * 100,
                            blackCount,
                            sampled.count
                        )
                    )
                )
            } else if blackCount > 0 {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .warning,
                        code: "black_frames_detected",
                        message: "采样中有 \(blackCount) 帧接近黑场"
                    )
                )
            }
        }
        let frozen = frozenTransitions(
            sampled,
            threshold: expectations.freezeDifferenceThreshold
        )
        let frozenLimit = max(1, (sampled.count - 1) / 2)
        if frozen >= frozenLimit && !sampled.isEmpty {
            issues.append(
                DeliveryCheckIssue(
                    severity: .warning,
                    code: "frozen_frames",
                    message: "采样中有 \(frozen) 处连续画面几乎无变化"
                )
            )
        }
        var loudness: LoudnessReport?
        if !audioTracks.isEmpty {
            do {
                let report = try await LoudnessAnalyzer.analyze(url: url)
                loudness = report
                checkLoudness(report, expectations: expectations, issues: &issues)
            } catch {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .error,
                        code: "loudness_analysis_failed",
                        message: "响度分析失败：\(error.localizedDescription)"
                    )
                )
            }
        }
        var silenceSeconds: Double?
        if expectations.checkSilence, !audioTracks.isEmpty {
            do {
                let samples = try await BeatAnalyzer.decodeMono(
                    url: url,
                    sampleRate: 22_050
                )
                let options = SilenceDetectionOptions(
                    thresholdDb: expectations.silenceThresholdDb,
                    margin: 0,
                    minimumSilence: expectations.minimumSilenceSeconds,
                    minimumKept: 0.1
                )
                let result = try SilenceDetector.detect(
                    samples: samples,
                    sampleRate: 22_050,
                    options: options
                )
                silenceSeconds = result.removedDuration
                if result.removedDuration >= expectations.minimumSilenceSeconds {
                    issues.append(
                        DeliveryCheckIssue(
                            severity: .warning,
                            code: "silence_detected",
                            message: String(
                                format: "检测到 %.2f 秒静音段",
                                result.removedDuration
                            )
                        )
                    )
                }
            } catch {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .warning,
                        code: "silence_detection_failed",
                        message: "静音检测失败：\(error.localizedDescription)"
                    )
                )
            }
        }
        let passed = !issues.contains { $0.severity == .error }
        return DeliveryCheckReport(
            passed: passed,
            issues: issues,
            durationSeconds: duration,
            width: width,
            height: height,
            frameRate: frameRate,
            videoTrackCount: videoTracks.count,
            audioTrackCount: audioTracks.count,
            sampledFrameCount: sampled.count,
            blackFrameCount: blackCount,
            frozenTransitionCount: frozen,
            integratedLufs: loudness.flatMap {
                $0.integratedLoudness.isFinite ? $0.integratedLoudness : nil
            },
            truePeakDbtp: loudness.flatMap {
                $0.truePeak.isFinite ? $0.truePeak : nil
            },
            silenceSeconds: silenceSeconds
        )
    }

    private static func checkTechnical(
        duration: Double?,
        width: Int?,
        height: Int?,
        frameRate: Double?,
        expectations: DeliveryCheckExpectations,
        issues: inout [DeliveryCheckIssue]
    ) {
        if let expected = expectations.expectedDuration {
            let expectedSeconds = EditTime.seconds(expected)
            if let duration {
                if abs(duration - expectedSeconds) > expectations.durationToleranceSeconds {
                    issues.append(
                        DeliveryCheckIssue(
                            severity: .error,
                            code: "duration_mismatch",
                            message: String(
                                format: "时长 %.2fs 与目标 %.2fs 相差过大",
                                duration,
                                expectedSeconds
                            )
                        )
                    )
                }
            } else {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .error,
                        code: "duration_mismatch",
                        message: "导出文件没有可读时长"
                    )
                )
            }
        }
        if let expectedWidth = expectations.expectedWidth,
           let width,
           width != expectedWidth {
            issues.append(
                DeliveryCheckIssue(
                    severity: .error,
                    code: "dimension_mismatch",
                    message: "宽度 \(width) 与目标 \(expectedWidth) 不符"
                )
            )
        }
        if let expectedHeight = expectations.expectedHeight,
           let height,
           height != expectedHeight {
            issues.append(
                DeliveryCheckIssue(
                    severity: .error,
                    code: "dimension_mismatch",
                    message: "高度 \(height) 与目标 \(expectedHeight) 不符"
                )
            )
        }
        if let expected = expectations.expectedFrameRate,
           let frameRate {
            let expectedRate = EditTime.seconds(expected)
            if expectedRate > 0, abs(frameRate - expectedRate) > expectations.frameRateTolerance {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .error,
                        code: "frame_rate_mismatch",
                        message: String(
                            format: "帧率 %.2f 与目标 %.2f 不符",
                            frameRate,
                            expectedRate
                        )
                    )
                )
            }
        }
    }

    private static func checkLoudness(
        _ report: LoudnessReport,
        expectations: DeliveryCheckExpectations,
        issues: inout [DeliveryCheckIssue]
    ) {
        if report.truePeak.isFinite {
            if report.truePeak > 0 {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .error,
                        code: "true_peak_clipping",
                        message: String(
                            format: "真峰值 %.2f dBTP 超过 0 dBTP",
                            report.truePeak
                        )
                    )
                )
            } else if report.truePeak > expectations.truePeakCeilingDbtp {
                issues.append(
                    DeliveryCheckIssue(
                        severity: .warning,
                        code: "true_peak_high",
                        message: String(
                            format: "真峰值 %.2f dBTP 高于 %.2f dBTP",
                            report.truePeak,
                            expectations.truePeakCeilingDbtp
                        )
                    )
                )
            }
        }
        guard let target = expectations.targetLoudnessLufs else { return }
        guard report.integratedLoudness.isFinite else {
            issues.append(
                DeliveryCheckIssue(
                    severity: .warning,
                    code: "loudness_undefined",
                    message: "整体响度低于绝对门限，无法测出 LUFS"
                )
            )
            return
        }
        let delta = abs(report.integratedLoudness - target)
        if delta > expectations.loudnessToleranceLu {
            issues.append(
                DeliveryCheckIssue(
                    severity: .warning,
                    code: "loudness_off_target",
                    message: String(
                        format: "整体响度 %.1f LUFS 偏离目标 %.1f LUFS",
                        report.integratedLoudness,
                        target
                    )
                )
            )
        }
    }

    private static func frozenTransitions(
        _ frames: [SampledFrame],
        threshold: Double
    ) -> Int {
        guard frames.count >= 2 else { return 0 }
        var count = 0
        for index in 1..<frames.count {
            let left = frames[index - 1].signature
            let right = frames[index].signature
            guard left.count == right.count, !left.isEmpty else { continue }
            var sum = 0.0
            for value in 0..<left.count {
                sum += abs(left[value] - right[value])
            }
            if sum / Double(left.count) < threshold {
                count += 1
            }
        }
        return count
    }

    private static func sampleFrames(
        asset: AVURLAsset,
        track: AVAssetTrack,
        duration: Double
    ) async throws -> [SampledFrame] {
        guard duration > 0 else { return [] }
        let fractions = [0.08, 0.18, 0.28, 0.38, 0.5, 0.62, 0.72, 0.82, 0.92]
        var frames: [SampledFrame] = []
        for fraction in fractions {
            let seconds = duration * fraction
            let reader = try AVAssetReader(asset: asset)
            let start = CMTime(seconds: seconds, preferredTimescale: 600)
            let step = CMTime(seconds: 0.25, preferredTimescale: 600)
            reader.timeRange = CMTimeRange(start: start, duration: step)
            let output = AVAssetReaderTrackOutput(
                track: track,
                outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String:
                        kCVPixelFormatType_32BGRA
                ]
            )
            guard reader.canAdd(output) else {
                throw DeliveryCheckError.frameSampling
            }
            reader.add(output)
            guard reader.startReading() else {
                throw DeliveryCheckError.frameSampling
            }
            guard let buffer = output.copyNextSampleBuffer(),
                  let pixelBuffer = CMSampleBufferGetImageBuffer(buffer) else {
                throw DeliveryCheckError.frameSampling
            }
            frames.append(
                SampledFrame(
                    luma: ExportProbe.meanLuma(of: pixelBuffer),
                    signature: signature(of: pixelBuffer)
                )
            )
        }
        return frames
    }

    /// Small grayscale thumbnail used to compare nearby sampled frames.
    private static func signature(of buffer: CVPixelBuffer) -> [Double] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 0, height > 0, bytesPerRow > 0 else { return [] }
        let columns = 16
        let rows = 9
        var values: [Double] = []
        values.reserveCapacity(columns * rows)
        for rowIndex in 0..<rows {
            let row = min(height - 1, rowIndex * height / rows + height / (rows * 2))
            let pointer = base
                .advanced(by: row * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for columnIndex in 0..<columns {
                let column = min(
                    width - 1,
                    columnIndex * width / columns + width / (columns * 2)
                )
                let offset = column * 4
                let blue = Double(pointer[offset])
                let green = Double(pointer[offset + 1])
                let red = Double(pointer[offset + 2])
                values.append(
                    (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
                )
            }
        }
        return values
    }
}

private enum DeliveryCheckError: Error {
    case frameSampling
}

// swiftlint:enable file_length type_body_length function_body_length function_parameter_count cyclomatic_complexity
