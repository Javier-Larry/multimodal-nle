// swiftlint:disable function_body_length
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    /// Tracks the largest face in the video under the selected text clip and
    /// writes ordinary position keyframes so the text follows it. The result
    /// is undoable and trims/speed remapping keep working like any keyframe.
    public func trackSelectedTextToVideo(
        target trackingTarget: TrackingTarget = .face,
        followScale: Double = 0
    ) async {
        guard !isAnalyzing else { return }
        guard let text = selectedClip, text.sourceKind == .text else {
            fail("先选中一个文字片段，再让它跟随下方视频。")
            return
        }
        guard
            let target = TextTrackingTargetResolver.resolve(
                textClipID: text.id,
                tracks: tracks,
                availableAssetIDs: Set(assetURLs.keys)
            ),
            let videoClip = allClips.first(where: { $0.id == target.videoClipID }),
            let url = assetURLs[videoClip.assetID]
        else {
            fail("文字片段下方没有可跟踪的视频片段（需要同一时段有视频）。")
            return
        }

        isAnalyzing = true
        defer { isAnalyzing = false }
        let path: TrackingPath
        do {
            path = try await trackPath(
                url: url,
                sourceRange: target.sourceRange,
                target: trackingTarget
            )
        } catch {
            fail(Self.trackingFailureMessage(for: error))
            return
        }

        guard selectedClipID == text.id else {
            fail("选中片段已变化，未应用文字追踪。")
            return
        }
        do {
            let result = try TextTracker.animation(
                samples: path.samples,
                timing: target.timing,
                baseTransform: text.transform,
                existing: text.animation,
                options: TextTrackingOptions(
                    smoothingRadius: 2,
                    simplifyTolerance: 0.0008,
                    followScale: followScale
                )
            )
            setSelectedClipAnimation(result.animation)
            let lost = result.lostSamples > 0
                ? "，丢失 \(result.lostSamples) 帧已保持"
                : ""
            succeed("已生成文字追踪关键帧（\(result.keyframeCount) 个\(lost)）。")
        } catch {
            fail("文字追踪关键帧生成失败：\(error)")
        }
    }

    private func trackPath(
        url: URL,
        sourceRange: TimeRange,
        target: TrackingTarget
    ) async throws -> TrackingPath {
        let options = MotionTrackingOptions(
            sampleInterval: 1.0 / 24.0,
            maxSamples: 600,
            analysisLongEdge: 640,
            minimumConfidence: 0.3,
            redetectFaces: true,
            trackingLevel: .fast
        )
        return try await MotionTracker.track(
            assetURL: url,
            sourceRange: sourceRange,
            target: target,
            options: options
        )
    }

    private static func trackingFailureMessage(for error: Error) -> String {
        switch error {
        case MotionTrackingError.noTargetFound:
            "在下方视频中没有检测到人脸。"
        case MotionTrackingError.noFrames:
            "无法从视频中读取画面帧。"
        case MotionTrackingError.unreadableAsset:
            "视频素材无法读取，可能已移动或删除。"
        default:
            "文字追踪失败：\(error)"
        }
    }
}

// swiftlint:enable function_body_length
