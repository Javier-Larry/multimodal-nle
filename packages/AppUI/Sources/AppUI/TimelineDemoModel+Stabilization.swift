@preconcurrency import AVFoundation
import Foundation
import TimelineCore
import Vision

/// Approximate stabilization: Vision translation registration on sampled
/// frames produces inverse position keyframes. The source file is untouched,
/// so the result is fully undoable and adjustable.
extension TimelineDemoModel {
    public func stabilizeSelectedClip() async {
        guard !isAnalyzing else { return }
        guard
            let clip = selectedClip,
            let url = assetURLs[clip.assetID]
        else {
            fail("先选中一个带真实素材的片段。")
            return
        }
        isAnalyzing = true
        defer { isAnalyzing = false }

        let sourceStart = Double(clip.sourceRange.start.num)
            / Double(clip.sourceRange.start.den)
        let sourceEnd = Double(clip.sourceRange.end.num)
            / Double(clip.sourceRange.end.den)
        let speed = Double(clip.speed.num) / Double(clip.speed.den)
        let samples = await Task.detached {
            Self.trackMotion(url: url, start: sourceStart, end: sourceEnd)
        }.value

        guard samples.count > 2 else {
            fail("无法从这段素材提取稳定运动（帧太少）。")
            return
        }
        let duration = Double(clip.destRange.duration.num)
            / Double(clip.destRange.duration.den)
        guard
            let animation = buildStabilization(
                samples: samples,
                sourceStart: sourceStart,
                speed: speed,
                duration: duration
            )
        else {
            fail("防抖关键帧生成失败。")
            return
        }
        setSelectedClipAnimation(animation)
        succeed("已生成防抖关键帧（\(samples.count) 个采样点）。")
    }

    private struct MotionSample: Sendable {
        let seconds: Double
        let offsetX: Double
        let offsetY: Double
        let width: Double
        let height: Double
    }

    nonisolated private static func trackMotion(
        url: URL,
        start: Double,
        end: Double
    ) -> [MotionSample] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 360)
        let tolerance = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let interval = 0.1
        let count = min(max(Int((end - start) / interval), 2), 300)
        var previous: CGImage?
        var cumulativeX = 0.0
        var cumulativeY = 0.0
        var samples: [MotionSample] = []

        for index in 0..<count {
            let seconds = start + Double(index) * interval
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let image = try? generator.copyCGImage(at: time, actualTime: nil) else {
                continue
            }
            if let previous {
                let request = VNTranslationalImageRegistrationRequest(
                    targetedCGImage: previous
                )
                let handler = VNImageRequestHandler(cgImage: image)
                if (try? handler.perform([request])) != nil,
                   let alignment = request.results?.first?.alignmentTransform {
                    cumulativeX += alignment.tx
                    cumulativeY += alignment.ty
                }
            }
            samples.append(
                MotionSample(
                    seconds: seconds,
                    offsetX: cumulativeX,
                    offsetY: cumulativeY,
                    width: Double(image.width),
                    height: Double(image.height)
                )
            )
            previous = image
        }
        return samples
    }

    private func buildStabilization(
        samples: [MotionSample],
        sourceStart: Double,
        speed: Double,
        duration: Double
    ) -> ClipAnimation? {
        let window = 3
        var xFrames: [(Double, Double)] = []
        var yFrames: [(Double, Double)] = []
        var lastTime = -1.0

        for (index, sample) in samples.enumerated() {
            let lower = max(index - window, 0)
            let upper = min(index + window, samples.count - 1)
            var smoothX = 0.0
            var smoothY = 0.0
            for neighbor in lower...upper {
                smoothX += samples[neighbor].offsetX
                smoothY += samples[neighbor].offsetY
            }
            let divisor = Double(upper - lower + 1)
            smoothX /= divisor
            smoothY /= divisor
            let correctionX = smoothX - sample.offsetX
            let correctionY = smoothY - sample.offsetY

            let destination = max(
                (sample.seconds - sourceStart) / max(speed, 0.01),
                0
            )
            guard destination <= duration, destination > lastTime else { continue }
            lastTime = destination
            let positionX = min(max(-correctionX / max(sample.width, 1), -0.15), 0.15)
            let positionY = min(max(-correctionY / max(sample.height, 1), -0.15), 0.15)
            xFrames.append((destination, positionX))
            yFrames.append((destination, positionY))
        }
        guard xFrames.count > 1 else { return nil }

        guard
            let xTrack = try? TransformTrack(
                property: .positionX,
                keyframes: try xFrames.map { seconds, value in
                    try TransformKeyframe(time: time(seconds), value: value)
                }
            ),
            let yTrack = try? TransformTrack(
                property: .positionY,
                keyframes: try yFrames.map { seconds, value in
                    try TransformKeyframe(time: time(seconds), value: value)
                }
            )
        else {
            return nil
        }
        return try? ClipAnimation(tracks: [xTrack, yTrack])
    }

    private func time(_ seconds: Double) -> RationalTime {
        (try? RationalTime(
            num: Int64((seconds * 600).rounded()),
            den: 600
        )) ?? .zero
    }
}
