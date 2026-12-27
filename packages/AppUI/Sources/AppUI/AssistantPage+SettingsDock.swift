// swiftlint:disable file_length
import AutoEdit
import EditTools
import SwiftUI
import TimelineCore

// The harness-style control deck: a always-visible mode bar plus a collapsible
// parameter tray directly under the composer. It replaces the old right column
// so the conversation gets the full width of the page.
extension AssistantPage {
    var settingsDock: some View {
        VStack(spacing: 0) {
            modeBar
            if showsDockSettings {
                Divider().overlay(EditorPalette.stroke)
                dockTray
                    .padding(12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 10)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    InstrumentColor.edgeLight.color(opacity: 0.3),
                    lineWidth: 1
                )
        }
    }

    private var modeBar: some View {
        HStack(spacing: 10) {
            Picker("方式", selection: modeSelection) {
                ForEach(PageMode.allCases, id: \.self) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 330)
            Text(dockSummary)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if mode == .agent, agentMode == .onlyCut {
                Button {
                    showsOnlyCutPicker = true
                } label: {
                    Label(onlyCutModeBarLabel, systemImage: "scope")
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
                .help("重新选择 Only Cut 的目标片段")
            }
            if mode == .theme, !model.themeHistory.isEmpty {
                Button("历史 \(model.themeHistory.count)") {
                    showsDockSettings = true
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("查看主题成片历史")
            }
            Button(showsDockSettings ? "收起参数" : "参数") {
                withAnimation(InstrumentMotion.selection) {
                    showsDockSettings.toggle()
                }
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help(showsDockSettings ? "收起生成参数" : "展开生成参数")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .tint(EditorPalette.accent)
    }

    private var modeSelection: Binding<PageMode> {
        Binding(
            get: { mode },
            set: { newValue in
                guard newValue != mode else { return }
                mode = newValue
                if newValue != .agent {
                    onlyCutClipID = nil
                    if agentMode == .onlyCut { agentMode = .cut }
                }
            }
        )
    }

    private var agentModeSelection: Binding<EditAgentMode> {
        Binding(
            get: { agentMode },
            set: { newValue in
                if newValue == agentMode {
                    if newValue == .onlyCut { showsOnlyCutPicker = true }
                    return
                }
                if newValue == .onlyCut {
                    previousAgentMode = agentMode == .onlyCut ? .cut : agentMode
                    onlyCutClipID = nil
                    agentMode = .onlyCut
                    showsOnlyCutPicker = true
                } else {
                    agentMode = newValue
                    onlyCutClipID = nil
                }
            }
        )
    }

    /// If the picker is cancelled without a target, Only Cut is not armed at
    /// all: fall back to the previous mode rather than leaving a mode that
    /// cannot send.
    func handleOnlyCutPickerDismiss() {
        guard agentMode == .onlyCut, onlyCutClipID == nil else { return }
        let fallback = previousAgentMode == .onlyCut ? .cut : previousAgentMode
        agentMode = fallback
        onlyCutClipID = nil
    }

    private var dockSummary: String {
        switch mode {
        case .template:
            "时长由素材决定"
        case .free:
            "自由主题 · \(Int(duration))s"
        case .agent:
            switch agentMode {
            case .plan: "先计划 · 只读"
            case .cut: "开剪 · \(agentCandidateCount) 个候选"
            case .onlyCut: "只剪这一段"
            }
        case .theme:
            "本地素材 · 字幕" + themeCaptionMode.displayName
        }
    }

    private var onlyCutModeBarLabel: String {
        guard let choice = model.onlyCutChoice(for: onlyCutClipID) else {
            return "选择片段…"
        }
        return "仅编辑：\(choice.title)"
    }

    @ViewBuilder
    private var dockTray: some View {
        VStack(alignment: .leading, spacing: 10) {
            modeColumns
            Divider().overlay(EditorPalette.stroke)
            dockFooter
        }
        .tint(EditorPalette.accent)
    }

    @ViewBuilder
    private var modeColumns: some View {
        switch mode {
        case .template:
            templateDock
        case .free:
            freeDock
        case .agent:
            agentDock
        case .theme:
            VStack(alignment: .leading, spacing: 12) {
                themeDock
                themeHistorySection
            }
        }
    }

    // MARK: - Template

    private var templateDock: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("模板", selection: $template) {
                    ForEach(EditTemplateKind.allCases, id: \.self) { value in
                        Text(value.displayName).tag(value)
                    }
                }
                .controlSize(.small)
                .font(InstrumentTypography.caption)
                TextField("片头标题", text: $title)
                    .textFieldStyle(.plain)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .instrumentInputChrome()
                if template.needsNarration {
                    Picker("口播素材", selection: $talkID) {
                        Text("未选择").tag(AssetID?.none)
                        ForEach(model.talkAssetChoices, id: \.id) { choice in
                            Text(choice.name).tag(AssetID?.some(choice.id))
                        }
                    }
                    .controlSize(.small)
                    .font(InstrumentTypography.caption)
                    TextField("主播名字条（可空）", text: $hostName)
                        .textFieldStyle(.plain)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.bone.color)
                        .instrumentInputChrome()
                }
                Picker("背景音乐（可空）", selection: $musicID) {
                    Text("无").tag(AssetID?.none)
                    ForEach(model.musicAssetChoices, id: \.id) { choice in
                        Text(choice.name).tag(AssetID?.some(choice.id))
                    }
                }
                .controlSize(.small)
                .font(InstrumentTypography.caption)
                if template == .promo {
                    TextField("宣传语（可空）", text: $tagline)
                        .textFieldStyle(.plain)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.bone.color)
                        .instrumentInputChrome()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    stylePicker
                    pacingPicker
                }
                templateToggles
                durationNote
                TemplatePresetsView(current: currentPreset) { preset in
                    apply(preset)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var templateToggles: some View {
        HStack(spacing: 14) {
            Toggle("标题逐字出现", isOn: $typewriterTitle)
                .controlSize(.small)
                .toggleStyle(.switch)
                .font(InstrumentTypography.caption)
                .tint(InstrumentColor.signal.color)
            if template.needsNarration {
                Toggle("生成口播字幕", isOn: $subtitles)
                        .controlSize(.small)
                    .toggleStyle(.switch)
                    .font(InstrumentTypography.caption)
                    .tint(InstrumentColor.signal.color)
            }
        }
        if template.needsNarration, musicID != nil {
            Toggle("口播时压低音乐", isOn: $duckMusic)
                .controlSize(.small)
                .toggleStyle(.switch)
                .font(InstrumentTypography.caption)
                .tint(InstrumentColor.signal.color)
        }
    }

    private var durationNote: some View {
        HStack(alignment: .top, spacing: 6) {
            InstrumentLamp(
                color: InstrumentColor.signal,
                isOn: true,
                size: 5
            )
            .padding(.top, 4)
            Text("不限制时长：镜头长度由所选素材决定，模板生成不需要 key。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var currentPreset: TemplatePreset {
        TemplatePreset(
            name: title.isEmpty ? "未命名" : title,
            template: template,
            title: title,
            hostName: hostName,
            tagline: tagline,
            style: style,
            pacing: pacing,
            durationSeconds: duration,
            typewriterTitle: typewriterTitle,
            subtitles: subtitles,
            duckMusic: duckMusic
        )
    }

    private func apply(_ preset: TemplatePreset) {
        template = preset.template
        title = preset.title
        hostName = preset.hostName
        tagline = preset.tagline
        style = preset.style
        pacing = preset.pacing
        duration = preset.durationSeconds
        typewriterTitle = preset.typewriterTitle
        subtitles = preset.subtitles
        duckMusic = preset.duckMusic
    }

    // MARK: - Free theme

    private var freeDock: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("模型：\(settings.kind.displayName) · \(settings.model)")
                    .font(InstrumentTypography.mono(10))
                    .foregroundStyle(InstrumentColor.smoke.color)
                TextField("主题 / 提示词", text: $theme, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(2...4)
                    .instrumentInputChrome()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    stylePicker
                    pacingPicker
                }
                HStack(spacing: 10) {
                    Text("目标时长")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.linen.color)
                    Slider(value: $duration, in: 5...90, step: 5)
                        .controlSize(.small)
                        .tint(EditorPalette.accent)
                    Text("\(Int(duration))s")
                        .font(InstrumentTypography.readoutSmall)
                        .foregroundStyle(InstrumentColor.bone.color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var stylePicker: some View {
        Picker("风格", selection: $style) {
            ForEach(EditStyle.allCases, id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .controlSize(.small)
        .font(InstrumentTypography.caption)
        .frame(maxWidth: .infinity)
    }

    var pacingPicker: some View {
        Picker("节奏", selection: $pacing) {
            ForEach(EditPacing.allCases, id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .controlSize(.small)
        .font(InstrumentTypography.caption)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Agent

    private var agentDock: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("模型：\(settings.kind.displayName) · \(settings.model)")
                    .font(InstrumentTypography.mono(10))
                    .foregroundStyle(InstrumentColor.smoke.color)
                Picker("模式", selection: agentModeSelection) {
                    Text("先计划").tag(EditAgentMode.plan)
                    Text("开剪").tag(EditAgentMode.cut)
                    Text("只剪这一段").tag(EditAgentMode.onlyCut)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .font(InstrumentTypography.caption)
                agentModeDetail
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                agentModeNotes
                Text("上下文超过约 4.8 万字会自动压缩旧工具结果，不额外调用模型。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var agentModeDetail: some View {
        if agentMode == .plan {
            Text("只读计划：只暴露 get_timeline 和可用时的 web_search，不改时间线。确认后点「按计划开剪」。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("候选数", selection: $agentCandidateCount) {
                Text("1 个").tag(1)
                Text("2 个").tag(2)
                Text("3 个").tag(3)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .font(InstrumentTypography.caption)
            if agentMode == .onlyCut {
                onlyCutTargetRow
            }
        }
    }

    private var onlyCutTargetRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("目标片段")
                    .font(InstrumentTypography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(InstrumentColor.linen.color)
                Text(onlyCutTargetDescription)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(
                        onlyCutClipID == nil
                            ? InstrumentColor.warning.color
                            : InstrumentColor.smoke.color
                    )
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(onlyCutClipID == nil ? "选择片段…" : "重新选择…") {
                showsOnlyCutPicker = true
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
        }
        .padding(8)
        .background {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusControl,
                style: .continuous
            )
            .fill(InstrumentColor.hideBase.color)
            .overlay {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusControl,
                    style: .continuous
                )
                .strokeBorder(
                    InstrumentColor.edgeLight.color(opacity: 0.3),
                    lineWidth: 1
                )
            }
        }
    }

    private var onlyCutTargetDescription: String {
        guard let choice = model.onlyCutChoice(for: onlyCutClipID) else {
            return "还没有选择片段；未选中前不能发送。"
        }
        return String(
            format: "%@ · %@ · %.1fs–%.1fs",
            choice.title,
            choice.trackLabel,
            choice.startSeconds,
            choice.endSeconds
        )
    }

    @ViewBuilder
    private var agentModeNotes: some View {
        switch agentMode {
        case .plan:
            Text("计划不改时间线，只生成可确认的文字步骤。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .fixedSize(horizontal: false, vertical: true)
        case .cut:
            Text("指令作用于当前序列；应用后可以一次撤销。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .fixedSize(horizontal: false, vertical: true)
            Text(
                agentCandidateCount == 1
                    ? "一个候选，token 消耗最少。"
                    : "\(agentCandidateCount) 个候选会重复调用模型，按结构评分排序。"
            )
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.smoke.color)
            .fixedSize(horizontal: false, vertical: true)
        case .onlyCut:
            Text("工具栏与执行层都会强制限制：只能改选中的片段，不能新增、删除、分割或移动其它片段与轨道。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.signal.color(opacity: 0.9))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Text("应用后可以一次撤销。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Shared footer

    private var dockFooter: some View {
        HStack(spacing: 10) {
            Text("选中片段")
                .font(InstrumentTypography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(InstrumentColor.linen.color)
            Text(model.selectedClipDescription)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            Button("只重剪这一段") {
                model.recutSelectedSegmentFromAssistant()
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
            .disabled(!model.canRecutSelectedSegment)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                InstrumentLamp(
                    color: InstrumentColor.signal,
                    isOn: !model.assetURLs.isEmpty,
                    size: 5
                )
                Text("\(model.assetURLs.count) 个素材")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
        }
    }

    /// Starter prompts only prefill existing controls. They never send a
    /// request or touch the timeline; the user still confirms through the
    /// normal send action.
    func applyWelcomeSuggestion(_ suggestion: AssistantWelcomeSuggestion) {
        let prefill = suggestion.action.prefill
        mode = prefill.mode
        if let agentMode = prefill.agentMode {
            self.agentMode = agentMode
            onlyCutClipID = nil
        }
        if let template = prefill.template { self.template = template }
        if let title = prefill.title { self.title = title }
        if let theme = prefill.theme { self.theme = theme }
        draft = prefill.draft
        showsDockSettings = true
        composerFocused = true
    }
}
