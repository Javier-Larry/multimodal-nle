import SwiftUI

extension AssistantPage {
    func templateCandidateCard(
        _ candidate: TemplateAssistantCandidate
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(candidate.plan.title)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text(candidate.plan.template.displayName + " 模板")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            Text(candidate.summary)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
            Text(
                "片头 \(candidate.score.hasIntro ? "有" : "无") · "
                    + "片尾 \(candidate.score.hasOutro ? "有" : "无") · "
                    + "B-roll \(candidate.score.overlayCount)"
            )
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.smoke.color)
            if !candidate.plan.warnings.isEmpty {
                Text(candidate.plan.warnings.joined(separator: "；"))
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.warning.color)
            }
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.danger.color)
            }
            HStack(spacing: 8) {
                Button("应用为新序列") {
                    model.applyTemplateCandidate()
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                Button("追加到当前时间线") {
                    model.appendTemplateCandidateToCurrentTimeline()
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    func candidateCard(_ candidate: AssistantCandidate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(candidate.plan.name)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text("\(candidate.provider) · \(candidate.model)")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            Text(candidate.summary)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.danger.color)
            }
            HStack(spacing: 8) {
                Button("应用为新序列") {
                    model.applyAssistantCandidate()
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                Button("追加到当前时间线") {
                    model.appendAssistantCandidateToCurrentTimeline()
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusCard,
            style: .continuous
        )
        return shape.fill(InstrumentColor.hideBase.color)
            .overlay {
                shape.strokeBorder(EditorPalette.stroke, lineWidth: 1)
            }
    }
}
