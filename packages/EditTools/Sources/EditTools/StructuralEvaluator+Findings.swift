import Foundation
import TimelineCore

// Findings are separated from scoring so both files stay reviewable and a
// layout rule can change without touching the score maths.
extension StructuralEvaluator {
    /// Layout and rhythm problems, ordered by destination time.
    public static func findings(
        sequence: Sequence,
        aspectRatio: Double = 16.0 / 9.0,
        frameRate: RationalTime? = nil,
        maximumHookSeconds: Double? = nil,
        blueprint: EditBlueprint? = nil
    ) -> [EditFinding] {
        let primaryShots = sortedShots(in: primaryVideoTrack(in: sequence))
        var results = jumpCutFindings(primaryShots)
        results.append(contentsOf: flashFrameFindings(primaryShots, frameRate: frameRate))
        results.append(
            contentsOf: textFindings(sequence: sequence, aspectRatio: aspectRatio)
        )
        if let lateHook = lateHookFinding(
            sequence: sequence,
            primary: primaryShots,
            maximumHookSeconds: maximumHookSeconds
        ) {
            results.append(lateHook)
        }
        if let blueprint {
            results.append(contentsOf: blueprintFindings(sequence: sequence, blueprint: blueprint))
        }
        return results.sorted { ($0.timeSeconds ?? -1) < ($1.timeSeconds ?? -1) }
    }

    static func jumpCutFindings(_ shots: [Clip]) -> [EditFinding] {
        var results: [EditFinding] = []
        for (left, right) in zip(shots, shots.dropFirst()) {
            guard left.destRange.end == right.destRange.start,
                  let removed = jumpCutRemoval(left, right)
            else { continue }
            let removedText = String(format: "%.2f", EditTime.seconds(removed))
            results.append(
                EditFinding(
                    severity: .warning,
                    code: .jumpCut,
                    message: "jump cut: the same shot continues with "
                        + "\(removedText)s of source removed",
                    clipID: right.id,
                    timeSeconds: EditTime.seconds(right.destRange.start)
                )
            )
        }
        return results
    }

    /// Without a frame rate the flash-frame check is skipped; every other
    /// finding only needs times.
    static func flashFrameFindings(
        _ shots: [Clip],
        frameRate: RationalTime?
    ) -> [EditFinding] {
        let frameSeconds = frameRate.map { Double($0.den) / Double($0.num) } ?? 0
        guard frameSeconds.isFinite, frameSeconds > 0 else { return [] }
        return shots
            .filter { EditTime.seconds($0.destRange.duration) < 2 * frameSeconds }
            .map { shot in
                EditFinding(
                    severity: .warning,
                    code: .flashFrame,
                    message: "flash frame: shot lasts less than two frames",
                    clipID: shot.id,
                    timeSeconds: EditTime.seconds(shot.destRange.start)
                )
            }
    }

    static func lateHookFinding(
        sequence: Sequence,
        primary: [Clip],
        maximumHookSeconds: Double?
    ) -> EditFinding? {
        guard let maximumHookSeconds,
              let hook = hookSeconds(sequence: sequence, primary: primary),
              hook > maximumHookSeconds
        else {
            return nil
        }
        return EditFinding(
            severity: .warning,
            code: .lateHook,
            message: String(
                format: "the picture first changes at %.1fs; keep it within %.1fs",
                hook,
                maximumHookSeconds
            ),
            timeSeconds: hook
        )
    }

    /// Destination time of the first cut on the primary video track or the
    /// first text on screen, whichever comes first.
    static func hookSeconds(sequence: Sequence, primary: [Clip]) -> Double? {
        var candidates: [Double] = []
        if primary.count > 1 {
            candidates.append(EditTime.seconds(primary[1].destRange.start))
        }
        for track in sequence.tracks where track.kind == .video {
            for clip in track.clips where clip.sourceKind == .text {
                candidates.append(EditTime.seconds(clip.destRange.start))
            }
        }
        return candidates.min()
    }

    /// Media time skipped between two adjacent shots of one continuous take.
    private static func jumpCutRemoval(_ left: Clip, _ right: Clip) -> RationalTime? {
        guard left.assetID == right.assetID,
              left.sourceKind == .video,
              right.sourceKind == .video,
              left.transitionOut == nil,
              let removed = try? right.sourceRange.start - left.sourceRange.end,
              removed > .zero,
              EditTime.seconds(removed) < jumpCutWindowSeconds
        else {
            return nil
        }
        return removed
    }

    private static func textFindings(
        sequence: Sequence,
        aspectRatio: Double
    ) -> [EditFinding] {
        var results: [EditFinding] = []
        var boxes: [(clip: Clip, box: TextLayout.Box)] = []
        for track in sequence.tracks where track.kind == .video {
            for clip in track.clips where clip.sourceKind == .text {
                guard let text = clip.text else { continue }
                let box = TextLayout.box(
                    content: text.content,
                    fontSize: text.fontSize,
                    aspectRatio: aspectRatio
                )
                boxes.append((clip, box))
                results.append(contentsOf: textFitFindings(clip: clip, text: text, box: box))
            }
        }
        results.append(contentsOf: textOverlapFindings(boxes))
        return results
    }

    /// Reading speed, horizontal overflow, and title-safe placement of one
    /// text clip. These depend only on that clip, so they stay separate from
    /// the pairwise overlap check.
    private static func textFitFindings(
        clip: Clip,
        text: ClipText,
        box: TextLayout.Box
    ) -> [EditFinding] {
        var results: [EditFinding] = []
        let start = EditTime.seconds(clip.destRange.start)
        let duration = EditTime.seconds(clip.destRange.duration)
        let units = TextLayout.readingUnits(text.content)
        if duration > 0, units / duration > readingLimit {
            results.append(
                EditFinding(
                    severity: .error,
                    code: .textReadingSpeed,
                    message: String(
                        format: "text reads at %.1f units/s over %.1fs (limit %.0f)",
                        units / duration,
                        duration,
                        readingLimit
                    ),
                    clipID: clip.id,
                    timeSeconds: start
                )
            )
        }
        let safeHalf = 0.5 - safeInset
        let halfWidth = box.width * clip.transform.scale / 2
        let halfHeight = box.height * clip.transform.scale / 2
        if halfWidth > safeHalf {
            results.append(
                EditFinding(
                    severity: .error,
                    code: .textOverflow,
                    message: String(
                        format: "text line is about %.0f%% of the frame width",
                        halfWidth * 200
                    ),
                    clipID: clip.id,
                    timeSeconds: start
                )
            )
        } else if abs(clip.transform.positionX) + halfWidth > safeHalf
            || abs(clip.transform.positionY) + halfHeight > safeHalf {
            results.append(
                EditFinding(
                    severity: .warning,
                    code: .textUnsafe,
                    message: "text sits outside the title-safe area",
                    clipID: clip.id,
                    timeSeconds: start
                )
            )
        }
        return results
    }

    /// Two text clips that share screen time and screen space read as one
    /// unreadable block, even when each is fine on its own.
    private static func textOverlapFindings(
        _ boxes: [(clip: Clip, box: TextLayout.Box)]
    ) -> [EditFinding] {
        var results: [EditFinding] = []
        for index in boxes.indices {
            for other in boxes.indices where other > index {
                let (first, firstBox) = boxes[index]
                let (second, secondBox) = boxes[other]
                let overlapStart = max(first.destRange.start, second.destRange.start)
                let overlapEnd = min(first.destRange.end, second.destRange.end)
                guard overlapStart < overlapEnd else { continue }
                let deltaX = abs(first.transform.positionX - second.transform.positionX)
                let deltaY = abs(first.transform.positionY - second.transform.positionY)
                let halfWidth = (
                    firstBox.width * first.transform.scale
                        + secondBox.width * second.transform.scale
                ) / 2
                let halfHeight = (
                    firstBox.height * first.transform.scale
                        + secondBox.height * second.transform.scale
                ) / 2
                guard deltaX < halfWidth, deltaY < halfHeight else { continue }
                results.append(
                    EditFinding(
                        severity: .error,
                        code: .textOverlap,
                        message: "two text clips are on screen together at the same position",
                        clipID: second.id,
                        timeSeconds: EditTime.seconds(overlapStart)
                    )
                )
            }
        }
        return results
    }
}
