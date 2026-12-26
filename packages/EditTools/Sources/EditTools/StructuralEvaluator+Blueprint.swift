// swiftlint:disable function_body_length cyclomatic_complexity
import Foundation
import TimelineCore

extension StructuralEvaluator {
    /// Structural expectations checked against a timeline. A blueprint never
    /// changes the timeline; it only adds reviewable findings and a fit score.
    public static func blueprintShots(sequence: Sequence) -> [BlueprintShot] {
        let shots = sortedShots(in: primaryVideoTrack(in: sequence))
        return shots.map { clip in
            BlueprintShot(
                role: nil,
                clipID: clip.id,
                assetID: clip.assetID,
                startSeconds: EditTime.seconds(clip.destRange.start),
                durationSeconds: EditTime.seconds(clip.destRange.duration)
            )
        }
    }

    public static func blueprintFindings(
        sequence: Sequence,
        blueprint: EditBlueprint
    ) -> [EditFinding] {
        blueprintConformance(
            blueprint: blueprint,
            shots: blueprintShots(sequence: sequence),
            totalDurationSeconds: EditTime.seconds(sequence.duration)
        ).findings
    }

    public static func blueprintConformance(
        blueprint: EditBlueprint,
        shots inputShots: [BlueprintShot],
        totalDurationSeconds: Double? = nil
    ) -> (findings: [EditFinding], fit: Double) {
        let shots = inputShots.sorted { $0.startSeconds < $1.startSeconds }
        let total = totalDurationSeconds
            ?? shots.map(\.endSeconds).max()
            ?? 0
        var findings: [EditFinding] = []
        var checks = 0

        for (index, slot) in blueprint.slots.enumerated() {
            if index >= shots.count {
                checks += 1
                guard slot.required else { continue }
                findings.append(
                    EditFinding(
                        severity: .error,
                        code: .blueprintMissingSlot,
                        message: "blueprint slot \(index + 1) "
                            + "\"\(slot.id)\" (\(slot.role)) is missing",
                        timeSeconds: total > 0 ? total : nil
                    )
                )
                continue
            }
            let shot = shots[index]
            checks += 1
            if let role = shot.role, !role.isEmpty, role != slot.role {
                findings.append(
                    EditFinding(
                        severity: .error,
                        code: .blueprintOrder,
                        message: "slot \(index + 1) expects \(slot.role) "
                            + "but timeline has \(role)",
                        clipID: shot.clipID,
                        timeSeconds: shot.startSeconds
                    )
                )
            }
            if let minimum = slot.minimumSeconds {
                checks += 1
                if shot.durationSeconds < minimum - 0.001 {
                    findings.append(
                        EditFinding(
                            severity: .warning,
                            code: .blueprintDuration,
                            message: String(
                                format: "slot \"%@\" (%@) lasts %.2fs, shorter than %.2fs",
                                slot.id,
                                slot.role,
                                shot.durationSeconds,
                                minimum
                            ),
                            clipID: shot.clipID,
                            timeSeconds: shot.startSeconds
                        )
                    )
                }
            }
            if let maximum = slot.maximumSeconds {
                checks += 1
                if shot.durationSeconds > maximum + 0.001 {
                    findings.append(
                        EditFinding(
                            severity: .warning,
                            code: .blueprintDuration,
                            message: String(
                                format: "slot \"%@\" (%@) lasts %.2fs, longer than %.2fs",
                                slot.id,
                                slot.role,
                                shot.durationSeconds,
                                maximum
                            ),
                            clipID: shot.clipID,
                            timeSeconds: shot.startSeconds
                        )
                    )
                }
            }
            if let anchor = slot.anchor {
                checks += 1
                switch anchor {
                case .opening:
                    if index != 0 || shot.startSeconds > 0.05 {
                        findings.append(
                            EditFinding(
                                severity: .warning,
                                code: .blueprintAnchor,
                                message: "opening slot \"\(slot.id)\" "
                                    + "(\(slot.role)) must be the first shot at 0s",
                                clipID: shot.clipID,
                                timeSeconds: shot.startSeconds
                            )
                        )
                    }
                case .closing:
                    let gap = total > 0 ? abs(shot.endSeconds - total) : 0
                    if index != shots.count - 1
                        || (total > 0 && gap > blueprint.durationToleranceSeconds + 0.05) {
                        findings.append(
                            EditFinding(
                                severity: .warning,
                                code: .blueprintAnchor,
                                message: "closing slot \"\(slot.id)\" "
                                    + "(\(slot.role)) must be the last shot ending at the end",
                                clipID: shot.clipID,
                                timeSeconds: shot.startSeconds
                            )
                        )
                    }
                }
            }
        }

        if shots.count > blueprint.slots.count, !blueprint.allowExtraShots {
            for index in blueprint.slots.count..<shots.count {
                let shot = shots[index]
                checks += 1
                findings.append(
                    EditFinding(
                        severity: .warning,
                        code: .blueprintOrder,
                        message: "visual shot \(index + 1) is beyond the "
                            + "\(blueprint.slots.count) blueprint slots",
                        clipID: shot.clipID,
                        timeSeconds: shot.startSeconds
                    )
                )
            }
        }

        if blueprint.requireDistinctAdjacentAssets {
            for (left, right) in zip(shots, shots.dropFirst()) {
                checks += 1
                guard let leftAsset = left.assetID, leftAsset == right.assetID else {
                    continue
                }
                findings.append(
                    EditFinding(
                        severity: .warning,
                        code: .adjacentRepeat,
                        message: "adjacent blueprint slots reuse the same asset",
                        clipID: right.clipID,
                        timeSeconds: right.startSeconds
                    )
                )
            }
        }

        if let target = blueprint.targetDurationSeconds, total > 0 {
            checks += 1
            if abs(total - target) > blueprint.durationToleranceSeconds {
                findings.append(
                    EditFinding(
                        severity: .warning,
                        code: .blueprintDuration,
                        message: String(
                            format: "timeline lasts %.2fs, blueprint expects %.2fs",
                            total,
                            target
                        ),
                        timeSeconds: total
                    )
                )
            }
        }

        let fit = checks > 0
            ? max(0, min(1, 1 - Double(findings.count) / Double(checks)))
            : 1
        return (
            findings.sorted { ($0.timeSeconds ?? -1) < ($1.timeSeconds ?? -1) },
            fit
        )
    }
}

// swiftlint:enable function_body_length cyclomatic_complexity
