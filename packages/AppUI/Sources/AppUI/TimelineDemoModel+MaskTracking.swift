// swiftlint:disable function_body_length
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Tracks a face (or given target) over the selected clip and writes mask
    /// polygon keyframes so the mask follows it. One undo step.
    public func trackSelectedMask(
        _ mask: ClipMask,
        target: TrackingTarget = .face
    ) async {
        guard !isAnalyzing else { return }
        guard
            let clip = selectedClip,
            clip.sourceKind == .video,
            let url = assetURLs[clip.assetID]
        else {
            fail("先选中一个带真实视频的片段，再跟踪遮罩。")
            return
        }
        guard clip.masks.contains(where: { $0.id == mask.id }) else {
            fail("遮罩已不存在。")
            return
        }
        isAnalyzing = true
        defer { isAnalyzing = false }
        let path: TrackingPath
        do {
            path = try await MotionTracker.track(
                assetURL: url,
                sourceRange: clip.sourceRange,
                target: target,
                options: MotionTrackingOptions(
                    sampleInterval: 1.0 / 24.0,
                    maxSamples: 600,
                    analysisLongEdge: 640,
                    minimumConfidence: 0.3,
                    redetectFaces: true,
                    trackingLevel: .fast
                )
            )
        } catch {
            fail("遮罩跟踪失败：\(error)")
            return
        }
        let timing = TextTrackingTiming(
            sourceStart: clip.sourceRange.start,
            destinationOffset: .zero,
            clipDuration: clip.destRange.duration,
            speed: Double(clip.speed.num) / Double(clip.speed.den)
        )
        do {
            let result = try MaskTracker.keyframes(
                mask: mask,
                samples: path.samples,
                timing: timing,
                options: TextTrackingOptions(
                    smoothingRadius: 2,
                    simplifyTolerance: 0.001,
                    followScale: 0
                )
            )
            guard selectedClipID == clip.id else {
                fail("选中片段已变化，未应用遮罩跟踪。")
                return
            }
            var masks = clip.masks
            guard let index = masks.firstIndex(where: { $0.id == mask.id }) else {
                return
            }
            masks[index] = try ClipMask(
                id: mask.id,
                points: mask.points,
                feather: mask.feather,
                isInverted: mask.isInverted,
                smoothing: mask.smoothing,
                keyframes: result.keyframes
            )
            setSelectedClipMasks(masks)
            succeed("已生成遮罩跟踪关键帧（\(result.keyframes.count) 个）。")
        } catch {
            fail("遮罩跟踪关键帧生成失败：\(error)")
        }
    }

    public func clearSelectedMaskAnimation(_ mask: ClipMask) {
        guard let clip = selectedClip,
              let index = clip.masks.firstIndex(where: { $0.id == mask.id })
        else {
            return
        }
        var masks = clip.masks
        guard let updated = try? ClipMask(
            id: mask.id,
            points: mask.points,
            feather: mask.feather,
            isInverted: mask.isInverted,
            smoothing: mask.smoothing,
            keyframes: []
        ) else {
            return
        }
        masks[index] = updated
        setSelectedClipMasks(masks)
    }
}

// swiftlint:enable function_body_length
