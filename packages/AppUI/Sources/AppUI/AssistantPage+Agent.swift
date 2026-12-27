import AutoEdit
import EditTools
import SwiftUI

extension AssistantPage {
    func sendAgent(text: String, overrideMode: EditAgentMode? = nil) {
        let mode = overrideMode ?? agentMode
        agentMode = mode
        if mode != .onlyCut { onlyCutClipID = nil }
        if mode == .onlyCut, onlyCutClipID == nil {
            model.appendAssistantMessage(.assistant, "Only Cut 需要先选择一个目标片段。")
            return
        }
        let targetClipID = mode == .onlyCut ? onlyCutClipID : nil
        guard settings.isReady else {
            model.appendAssistantMessage(
                .assistant,
                "还不能调用模型：\(settings.statusText)。请先在 AI 模型设置里连接 DeepSeek。"
            )
            return
        }
        let provider = LLMProviderSettings(
            kind: settings.kind,
            model: settings.model,
            baseURL: settings.baseURL,
            includeImages: true
        )
        Task {
            await model.runAgentInstruction(
                text,
                candidateCount: agentCandidateCount,
                provider: provider,
                apiKey: settings.apiKey,
                allowCloud: settings.cloudAllowed,
                webSearchAPIKey: settings.deepSeekAPIKey,
                allowNetworkTools: settings.cloudEnabled,
                mode: mode,
                onlyCutClipID: targetClipID
            )
        }
    }

    // swiftlint:disable:next function_body_length
    func agentPlanCard(_ plan: AgentEditPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                InstrumentLamp(
                    color: InstrumentColor.signal,
                    isOn: true,
                    size: 5
                )
                Text("AI 剪辑计划")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("只读 · 未改时间线")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.signal.color(opacity: 0.82))
                Spacer()
                Button("放弃计划") { model.discardAgentPlan() }
                    .buttonStyle(InstrumentQuietButtonStyle())
            }
            Text(plan.text)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("按计划开剪") {
                    sendAgent(text: plan.instruction, overrideMode: .cut)
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                .disabled(model.agentStage != nil)
                Spacer()
                Text("\(plan.outcome.usage.totalTokens) tokens")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            if plan.outcome.contextCompactions > 0 {
                Text(
                    "上下文已压缩 \(plan.outcome.contextCompactions) 次"
                        + " · 省下约 \(plan.outcome.contextCharactersSaved) 字"
                )
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            }
        }
        .padding(12)
        .background {
            let shape = RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            shape.fill(InstrumentColor.hideBase.color)
                .overlay {
                    shape.strokeBorder(
                        InstrumentColor.signal.color(opacity: 0.22),
                        lineWidth: 1
                    )
                }
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(InstrumentColor.signal.color(opacity: 0.72))
                .frame(width: 2)
                .padding(.vertical, 10)
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
        )
    }

    var agentStreamingBubble: some View {
        HStack(alignment: .top, spacing: 8) {
            AgentOrbMark(size: 18)
            Text(model.agentStreamingText)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineSpacing(2)
                .padding(10)
                .background(
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusCard,
                        style: .continuous
                    )
                    .fill(InstrumentColor.hideBase.color)
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: InstrumentMetric.radiusCard,
                            style: .continuous
                        )
                        .strokeBorder(EditorPalette.stroke, lineWidth: 1)
                    }
                )
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 60)
        }
    }

    var agentCandidateSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                InstrumentLamp(
                    color: InstrumentColor.focus,
                    isOn: true,
                    size: 5
                )
                Text("AI 剪辑候选")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("按结构分排序")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                Spacer()
                Button("全部放弃") {
                    model.discardAgentCandidates()
                }
                .buttonStyle(InstrumentQuietButtonStyle())
            }
            ForEach(model.agentCandidates) { candidate in
                agentCandidateCard(candidate)
            }
        }
    }

    private func agentCandidateCard(_ candidate: AgentEditCandidate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            agentCandidateHeader(candidate)
            if candidate.outcome.contextCompactions > 0 {
                Text(
                    "上下文已压缩 \(candidate.outcome.contextCompactions) 次"
                        + " · 省下约 \(candidate.outcome.contextCharactersSaved) 字"
                )
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            }
            if !candidate.outcome.summary.isEmpty {
                Text(candidate.outcome.summary)
                    .font(InstrumentTypography.body)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if candidate.didReachLimit {
                Text("达到轮次上限，编辑可能不完整。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.warning.color)
            }
            agentStepLog(candidate)
            agentFindings(candidate)
            agentReviewSection(candidate)
            agentActionRow(candidate)
        }
        .padding(12)
        .background {
            let shape = RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            shape.fill(InstrumentColor.hideBase.color)
                .overlay {
                    shape.strokeBorder(EditorPalette.stroke, lineWidth: 1)
                }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(InstrumentColor.focus.color(opacity: 0.3))
                .frame(height: 1)
                .padding(.horizontal, 10)
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
        )
    }

    private func agentCandidateHeader(_ candidate: AgentEditCandidate) -> some View {
        HStack {
            Text("rank \(candidate.rankText)")
                .font(InstrumentTypography.readout)
                .foregroundStyle(InstrumentColor.focus.color)
            Text(candidate.summary)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Spacer()
            Text("\(candidate.outcome.usage.totalTokens) tokens")
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
        }
    }

    private func agentFindings(_ candidate: AgentEditCandidate) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(candidate.findings.indices, id: \.self) { index in
                let finding = candidate.findings[index]
                Text(
                    "[\(finding.severity.rawValue)] "
                        + "\(finding.code.rawValue): \(finding.message)"
                )
                .font(InstrumentTypography.caption)
                .foregroundStyle(findingColor(finding.severity))
            }
        }
    }

    private func findingColor(_ severity: EditFinding.Severity) -> Color {
        switch severity {
        case .error: InstrumentColor.danger.color
        case .warning: InstrumentColor.warning.color
        case .info: InstrumentColor.smoke.color
        }
    }

    @ViewBuilder
    private func agentReviewSection(_ candidate: AgentEditCandidate) -> some View {
        if model.agentReviewCandidateID == candidate.id,
           let review = model.agentReview {
            agentReviewView(review)
        }
    }

    private func agentActionRow(_ candidate: AgentEditCandidate) -> some View {
        HStack {
            Button("应用（可撤销）") {
                model.applyAgentCandidate(candidate)
            }
            .buttonStyle(InstrumentPrimaryButtonStyle())
            .disabled(model.agentStage != nil)
            Button("视觉复审") {
                let provider = LLMProviderSettings(
                    kind: settings.kind,
                    model: settings.model,
                    baseURL: settings.baseURL,
                    includeImages: true
                )
                Task {
                    await model.reviewAgentCandidate(
                        candidate,
                        provider: provider,
                        apiKey: settings.apiKey,
                        allowCloud: settings.cloudAllowed
                    )
                }
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
            .disabled(model.agentStage != nil)
            Spacer()
            Text("应用后当前序列被替换")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
        }
    }

    private func agentStepLog(_ candidate: AgentEditCandidate) -> some View {
        DisclosureGroup("步骤 \(candidate.outcome.steps.count)") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(candidate.outcome.steps.indices, id: \.self) { index in
                    let step = candidate.outcome.steps[index]
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(step.index + 1).")
                            .font(InstrumentTypography.readoutSmall)
                            .foregroundStyle(InstrumentColor.smoke.color)
                        Text(agentStepText(step))
                            .font(InstrumentTypography.caption)
                            .foregroundStyle(InstrumentColor.linen.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 3)
        }
        .font(InstrumentTypography.caption)
        .tint(InstrumentColor.linen.color)
    }

    private func agentStepText(_ step: AgentStep) -> String {
        let tools = step.calls.map(\.tool).joined(separator: ", ")
        let status: String
        if let result = step.toolResult {
            status = result.isOK ? "成功" : "失败：\(result.error?.message ?? "未知")"
        } else {
            status = "无工具调用"
        }
        let text = step.assistantText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return tools.isEmpty ? status : "\(tools) · \(status)"
            + (text.isEmpty ? "" : " · \(text.prefix(80))")
    }

    private func agentReviewView(_ review: DraftReviewReport) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("视觉复审 · \(review.summary)")
                .font(InstrumentTypography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(InstrumentColor.linen.color)
            if let critique = review.critique {
                ForEach(critique.issues.indices, id: \.self) { index in
                    Text("· \(critique.issues[index])")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
                ForEach(critique.suggestions.indices, id: \.self) { index in
                    Text("建议：\(critique.suggestions[index])")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
            } else {
                Text("没有配置视觉模型，只做了结构检查。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
            .fill(InstrumentColor.hideDeep.color)
            .overlay {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusControl,
                    style: .continuous
                )
                .strokeBorder(EditorPalette.stroke, lineWidth: 1)
            }
        )
    }
}
