// swiftlint:disable file_length
import SwiftUI

extension AssistantPage {
    func stageRow(_ stage: String) -> some View {
        HStack(spacing: 7) {
            AgentOrbMark(size: 16)
            Text(stage)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
            Spacer()
        }
    }

    var streamingRow: some View {
        HStack {
            Text(model.agentStreamingText)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineSpacing(2)
                .padding(10)
                .background(cardBackground)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 60)
        }
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusCard,
            style: .continuous
        )
        return shape.fill(InstrumentColor.hideBase.color)
            .overlay {
                shape.strokeBorder(
                    InstrumentColor.edgeLight.color(opacity: 0.3),
                    lineWidth: 1
                )
            }
    }

    var stepLog: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                showsSteps.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showsSteps ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text("执行步骤 \(model.agentToolEvents.count)")
                        .font(InstrumentTypography.caption)
                    if let last = model.agentToolEvents.last {
                        Text("· \(last.name)")
                            .font(InstrumentTypography.mono(10))
                            .foregroundStyle(InstrumentColor.smoke.color)
                    }
                    Spacer()
                }
                .foregroundStyle(InstrumentColor.linen.color)
            }
            .buttonStyle(.plain)
            if showsSteps {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.agentToolEvents) { event in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: icon(for: event.state))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(color(for: event.state))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.name)
                                    .font(InstrumentTypography.mono(10, weight: .semibold))
                                    .foregroundStyle(InstrumentColor.linen.color)
                                if !event.preview.isEmpty {
                                    Text(event.preview)
                                        .font(InstrumentTypography.caption)
                                        .foregroundStyle(InstrumentColor.smoke.color)
                                        .lineLimit(2)
                                }
                                if event.state != .running, !event.message.isEmpty {
                                    Text(event.message)
                                        .font(InstrumentTypography.caption)
                                        .foregroundStyle(color(for: event.state))
                                        .lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(8)
                .background(cardBackground)
            }
        }
    }

    private func icon(for state: AgentToolEvent.State) -> String {
        switch state {
        case .running: "circle.dotted"
        case .succeeded: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func color(for state: AgentToolEvent.State) -> Color {
        switch state {
        case .running: InstrumentColor.smoke.color
        case .succeeded: InstrumentColor.success.color
        case .failed: InstrumentColor.danger.color
        }
    }

    // swiftlint:disable:next function_body_length
    func questionCard(_ question: AgentQuestion) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                InstrumentLamp(color: InstrumentColor.signal, isOn: true, size: 6)
                Text("AI 想先确认")
                    .font(InstrumentTypography.mono(10, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(InstrumentColor.signal.color)
            }
            Text(question.prompt)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !question.options.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(question.options, id: \.self) { option in
                        Button(option) {
                            questionDraft = ""
                            model.answerAgentQuestion(option)
                        }
                        .buttonStyle(InstrumentSecondaryButtonStyle())
                    }
                }
            }
            if question.allowsFreeText {
                HStack(spacing: 6) {
                    TextField("其他想法…", text: $questionDraft)
                        .textFieldStyle(.plain)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.bone.color)
                        .instrumentInputChrome()
                        .onSubmit { submitQuestionDraft() }
                    Button("回答") { submitQuestionDraft() }
                        .buttonStyle(InstrumentPrimaryButtonStyle())
                        .disabled(
                            questionDraft
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                                .isEmpty
                        )
                }
            }
            if question.allowsSkip {
                Button("跳过，按你的判断来") {
                    questionDraft = ""
                    model.answerAgentQuestion(nil)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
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
                .strokeBorder(InstrumentColor.signal.color(opacity: 0.35), lineWidth: 1)
            }
        }
    }

    private func submitQuestionDraft() {
        let answer = questionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return }
        questionDraft = ""
        model.answerAgentQuestion(answer)
    }

    func approvalCard(_ approval: AgentApproval) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                InstrumentLamp(color: InstrumentColor.warning, isOn: true, size: 6)
                Text("需要你批准")
                    .font(InstrumentTypography.mono(10, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(InstrumentColor.warning.color)
            }
            Text(approval.summary)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
                .fixedSize(horizontal: false, vertical: true)
            Text("工具：\(approval.toolName)")
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .foregroundStyle(InstrumentColor.smoke.color)
            if !approval.detail.isEmpty {
                Text(approval.detail)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .textSelection(.enabled)
                    .lineLimit(8)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(InstrumentColor.hideDeep.color)
            }
            HStack(spacing: 8) {
                Button("允许一次") {
                    model.answerAgentApproval(true)
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                Button("拒绝") {
                    model.answerAgentApproval(false)
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    func errorCard(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("这次没有完成")
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.danger.color)
            Text(error)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineSpacing(2)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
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
                .strokeBorder(InstrumentColor.danger.color(opacity: 0.32), lineWidth: 1)
            }
        }
    }

    // swiftlint:disable:next function_body_length
    func outcomeCard(_ outcome: AgentOutcome) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                InstrumentLamp(
                    color: outcome.gatePassed
                        ? InstrumentColor.success
                        : InstrumentColor.warning,
                    isOn: true,
                    size: 6
                )
                Text(
                    outcome.gatePassed
                        ? "结果已通过结构检查"
                        : "结果有 \(outcome.findings.count) 条提醒"
                )
                .font(InstrumentTypography.mono(10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(
                    outcome.gatePassed
                        ? InstrumentColor.success.color
                        : InstrumentColor.warning.color
                )
                Spacer()
                if outcome.steps > 0 {
                    Text("\(outcome.steps) 轮 · \(outcome.toolCallCount) 次工具")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
            }
            if !outcome.findings.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(outcome.findings.prefix(6).enumerated()), id: \.offset) { _, finding in
                        Text("· \(finding)")
                            .font(InstrumentTypography.caption)
                            .foregroundStyle(InstrumentColor.linen.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("还没有改到你的时间线。应用后会切到剪辑页并开始播放；不满意可以撤销。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("应用并查看") {
                    model.applyAgentOutcome(view: true)
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                Button("仅应用") {
                    model.applyAgentOutcome(view: false)
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("丢弃") {
                    model.discardAgentOutcome()
                }
                .buttonStyle(InstrumentQuietButtonStyle())
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    var historyPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("AI 剪辑历史")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Spacer()
                Text("保存在本机")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider().overlay(EditorPalette.stroke)
            if model.agentRunHistory.isEmpty {
                Text("还没有完成的记录。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .padding(14)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.agentRunHistory) { record in
                            historyRow(record)
                            Divider().overlay(EditorPalette.stroke)
                        }
                    }
                }
                .frame(maxHeight: 360)
                HStack {
                    Spacer()
                    Button("清空历史") {
                        model.clearAgentRunHistory()
                    }
                    .buttonStyle(InstrumentQuietButtonStyle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private func historyRow(_ record: AgentRunRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(record.prompt)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(2)
            Text(record.summary.isEmpty ? record.title : record.summary)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
                .lineLimit(2)
            HStack(spacing: 6) {
                Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(InstrumentTypography.mono(9))
                    .foregroundStyle(InstrumentColor.smoke.color)
                Text(record.gatePassed ? "检查通过" : "\(record.findingCount) 条提醒")
                    .font(InstrumentTypography.mono(9))
                    .foregroundStyle(
                        record.gatePassed
                            ? InstrumentColor.success.color
                            : InstrumentColor.warning.color
                    )
                Spacer()
                Button("应用并查看") {
                    showsHistory = false
                    model.applyAgentRunRecord(record)
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
                Button {
                    model.deleteAgentRunRecord(record.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("删除这条记录")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
