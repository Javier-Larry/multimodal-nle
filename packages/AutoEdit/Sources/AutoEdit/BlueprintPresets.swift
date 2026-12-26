import EditTools
import Foundation
import TimelineCore

/// Builds structural blueprints from the planners' own intent and checks them
/// against the planned timeline. Blueprints are pure data and never change a
/// plan; they only produce deterministic findings and a fit score.
public enum BlueprintLibrary {
    public static func creative(
        archetype: CreativeArchetype,
        beats: [CreativeBeat],
        targetDuration: RationalTime? = nil
    ) -> EditBlueprint? {
        guard !beats.isEmpty else { return nil }
        let slots = beats.enumerated().compactMap { index, beat -> BlueprintSlot? in
            let seconds = EditTime.seconds(beat.duration)
            return try? BlueprintSlot(
                id: "\(archetype.rawValue)-\(index + 1)-\(beat.role.rawValue)",
                role: beat.role.rawValue,
                required: true,
                minimumSeconds: max(0.05, seconds - 0.05),
                maximumSeconds: seconds + 0.05,
                anchor: index == 0
                    ? .opening
                    : (index == beats.count - 1 ? .closing : nil)
            )
        }
        guard slots.count == beats.count else { return nil }
        return try? EditBlueprint(
            name: "creative-\(archetype.rawValue)",
            template: archetype.rawValue,
            targetDurationSeconds: targetDuration.map(EditTime.seconds),
            durationToleranceSeconds: 0.12,
            slots: slots,
            requireDistinctAdjacentAssets: true
        )
    }

    public static func template(
        kind: EditTemplateKind,
        speech: [TemplateClip],
        overlays: [TemplateClip],
        totalDuration: RationalTime
    ) -> EditBlueprint? {
        let narration = kind.needsNarration
        let primary = speech.isEmpty ? overlays : speech
        let sorted = primary.sorted {
            $0.destRange.start < $1.destRange.start
        }
        guard !sorted.isEmpty else { return nil }
        let role = narration ? "speech" : "visual"
        let slots = sorted.enumerated().compactMap { index, clip -> BlueprintSlot? in
            let seconds = EditTime.seconds(clip.destRange.duration)
            let anchor: BlueprintAnchor?
            if index == 0 {
                anchor = .opening
            } else if index == sorted.count - 1 {
                anchor = .closing
            } else {
                anchor = nil
            }
            return try? BlueprintSlot(
                id: "\(kind.rawValue)-\(index + 1)",
                role: role,
                required: true,
                minimumSeconds: max(0.05, seconds - 0.05),
                maximumSeconds: seconds + 0.05,
                anchor: anchor
            )
        }
        guard slots.count == sorted.count else { return nil }
        return try? EditBlueprint(
            name: "template-\(kind.rawValue)",
            template: kind.rawValue,
            targetDurationSeconds: EditTime.seconds(totalDuration),
            durationToleranceSeconds: 0.15,
            slots: slots,
            // Narration cuts reuse one talking-head asset by design; visual
            // templates expect adjacent shots from different takes.
            requireDistinctAdjacentAssets: !narration
        )
    }

    public static func templateConformance(
        plan: TemplatePlan
    ) -> (findings: [EditFinding], fit: Double) {
        guard let blueprint = plan.blueprint else {
            return ([], 1)
        }
        let primary = (plan.speech.isEmpty ? plan.overlays : plan.speech)
            .sorted { $0.destRange.start < $1.destRange.start }
        let shots = primary.map { clip in
            BlueprintShot(
                role: plan.template.needsNarration ? "speech" : "visual",
                clipID: nil,
                assetID: clip.assetID,
                startSeconds: EditTime.seconds(clip.destRange.start),
                durationSeconds: EditTime.seconds(clip.destRange.duration)
            )
        }
        return StructuralEvaluator.blueprintConformance(
            blueprint: blueprint,
            shots: shots,
            totalDurationSeconds: EditTime.seconds(plan.totalDuration)
        )
    }
}

/// Deterministic local critics used by the review council when no model is
/// configured. Each critic reads only the timeline and evaluator facts.
public struct LocalCriticReview: Codable, Hashable, Sendable {
    public let perspective: String
    public let summary: String
    public let findings: [EditFinding]

    public init(perspective: String, summary: String, findings: [EditFinding]) {
        self.perspective = perspective
        self.summary = summary
        self.findings = findings
    }
}

public enum LocalCritics {
    /// Runs deterministic structural/layout/blueprint review. It never
    /// proposes a new edit and never calls a model.
    public static func review(
        sequence: Sequence,
        context: EditScoreContext
    ) -> [LocalCriticReview] {
        let findings = StructuralEvaluator.findings(
            sequence: sequence,
            aspectRatio: context.aspectRatio,
            frameRate: context.frameRate,
            blueprint: context.blueprint
        )
        var reviews: [LocalCriticReview] = []
        let structural = findings.filter {
            !$0.code.isTextLayout
                && !isBlueprint($0.code)
                && $0.code != EditFinding.Code.jumpCut
        }
        reviews.append(
            LocalCriticReview(
                perspective: "rhythm",
                summary: structural.isEmpty
                    ? "节奏与转场没有问题"
                    : "节奏检查发现 \(structural.count) 个问题",
                findings: structural
            )
        )
        let text = findings.filter { $0.code.isTextLayout }
        reviews.append(
            LocalCriticReview(
                perspective: "text",
                summary: text.isEmpty
                    ? "字幕与标题布局可读"
                    : "文字布局发现 \(text.count) 个问题",
                findings: text
            )
        )
        let continuity = findings.filter {
            $0.code == EditFinding.Code.jumpCut
                || isBlueprint($0.code)
        }
        reviews.append(
            LocalCriticReview(
                perspective: "continuity",
                summary: continuity.isEmpty
                    ? "镜头连续性与素材变化正常"
                    : "连续性检查发现 \(continuity.count) 个问题",
                findings: continuity
            )
        )
        return reviews
    }

    private static func isBlueprint(_ code: EditFinding.Code) -> Bool {
        switch code {
        case .blueprintMissingSlot, .blueprintOrder, .blueprintDuration,
             .blueprintAnchor, .adjacentRepeat:
            true
        default:
            false
        }
    }
}
