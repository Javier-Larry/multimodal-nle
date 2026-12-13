import SwiftUI

extension AssistantPage {
    func templateCandidateCard(
        _ candidate: TemplateAssistantCandidate
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(candidate.plan.title)
                .font(.system(size: 12, weight: .semibold))
            Text(candidate.plan.template.displayName + " 模板")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
            Text(candidate.summary)
                .font(.system(size: 10))
            Text(
                "片头 \(candidate.score.hasIntro ? "有" : "无") · "
                    + "片尾 \(candidate.score.hasOutro ? "有" : "无") · "
                    + "B-roll \(candidate.score.overlayCount)"
            )
            .font(.system(size: 9))
            .foregroundStyle(EditorPalette.tertiaryText)
            if !candidate.plan.warnings.isEmpty {
                Text(candidate.plan.warnings.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            HStack {
                Button("应用为新序列") {
                    model.applyTemplateCandidate()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button("追加到当前时间线") {
                    model.appendTemplateCandidateToCurrentTimeline()
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.white.opacity(0.06))
        )
    }

    func candidateCard(_ candidate: AssistantCandidate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(candidate.plan.name)
                .font(.system(size: 12, weight: .semibold))
            Text("\(candidate.provider) · \(candidate.model)")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
            Text(candidate.summary)
                .font(.system(size: 10))
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            HStack {
                Button("应用为新序列") {
                    model.applyAssistantCandidate()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button("追加到当前时间线") {
                    model.appendAssistantCandidateToCurrentTimeline()
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.white.opacity(0.06))
        )
    }
}
