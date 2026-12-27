import AutoEdit
import EditTools
import SwiftUI
import TimelineCore

extension AssistantPage {
    var composerPlaceholder: String {
        if mode == .theme {
            return "描述主题和参考风格，例如：用这些素材剪一条雨夜城市短片，参考影视飓风，加字幕…"
        }
        return "说说想剪什么…"
    }

    var themeDock: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("画面素材：媒体池里的 \(model.themeVisualAssets.count) 个视频 / 照片")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                Picker("配乐（必选）", selection: themeMusicSelection) {
                    Text("未选择").tag(AssetID?.none)
                    ForEach(model.themeMusicAssets, id: \.id) { item in
                        Text(item.name).tag(AssetID?.some(item.id))
                    }
                }
                .controlSize(.small)
                .font(InstrumentTypography.caption)
                if model.themeMusicAssets.isEmpty {
                    Text("还没有配乐。主题成片不会自动下载素材；请先在媒体池导入音乐。")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.warning.color)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("只使用已导入的画面与配乐，不搜索、不下载新素材。")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.smoke.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                TextField("参考 / 风格（可空，例如：影视飓风）", text: $themeReference)
                    .textFieldStyle(.plain)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .instrumentInputChrome()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    Picker("字幕", selection: $themeCaptionMode) {
                        ForEach(ThemeCaptionMode.allCases, id: \.self) { value in
                            Text(value.displayName).tag(value)
                        }
                    }
                    .controlSize(.small)
                    .font(InstrumentTypography.caption)
                    .frame(maxWidth: .infinity)
                    Picker("时长", selection: $themeDuration) {
                        Text("自动（按素材）").tag(0.0)
                        Text("15 秒").tag(15.0)
                        Text("30 秒").tag(30.0)
                        Text("45 秒").tag(45.0)
                        Text("60 秒").tag(60.0)
                        Text("90 秒").tag(90.0)
                    }
                    .controlSize(.small)
                    .font(InstrumentTypography.caption)
                    .frame(maxWidth: .infinity)
                }
                HStack(alignment: .top, spacing: 12) {
                    themeStylePicker
                    themePacingPicker
                }
                Text(
                    "自动时长按已导入画面总长计算（最多 120 秒）；"
                        + "字幕自动时会判断纯风光片是否留白；配乐必须已导入且足够长。"
                )
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                Text("DeepSeek 只负责选镜头、写字幕与节奏；应用前只生成候选，不改时间线。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var themeMusicSelection: Binding<AssetID?> {
        Binding(
            get: { themeMusicID ?? model.themeMusicAssets.first?.id },
            set: { themeMusicID = $0 }
        )
    }

    func sendTheme(text: String) {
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
            includeImages: settings.includeImages
        )
        let target: Double? = themeDuration > 0 ? themeDuration : nil
        let request = ThemeAssistantRequest(
            prompt: text,
            reference: themeReference,
            style: themeStyle,
            pacing: themePacing,
            targetSeconds: target,
            captions: themeCaptionMode,
            musicAssetID: themeMusicID ?? model.themeMusicAssets.first?.id,
            provider: provider,
            apiKey: settings.apiKey,
            allowCloud: settings.cloudAllowed
        )
        Task {
            await model.generateThemeAssistant(request)
            model.appendThemeGenerationReply()
        }
    }

    private var themeStylePicker: some View {
        Picker("风格", selection: $themeStyle) {
            ForEach(EditStyle.allCases, id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .controlSize(.small)
        .font(InstrumentTypography.caption)
        .frame(maxWidth: .infinity)
    }

    private var themePacingPicker: some View {
        Picker("节奏", selection: $themePacing) {
            ForEach(EditPacing.allCases, id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .controlSize(.small)
        .font(InstrumentTypography.caption)
        .frame(maxWidth: .infinity)
    }

    // swiftlint:disable:next function_body_length
    func themeCandidateCard(_ candidate: ThemeAssistantCandidate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(candidate.title)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text("主题成片 · 本地素材")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
            Text(candidate.summary)
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
                .fixedSize(horizontal: false, vertical: true)
            if let names = themeUsedAssetNames(candidate) {
                Text("画面：\(names)")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            if !candidate.gateFailures.isEmpty {
                Text(candidate.gateFailures.joined(separator: "；"))
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.danger.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button("应用为新序列") {
                    model.applyThemeCandidate()
                }
                .buttonStyle(InstrumentPrimaryButtonStyle())
                Button("追加到当前时间线") {
                    model.appendThemeCandidateToCurrentTimeline()
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("放弃") {
                    model.discardThemeCandidate()
                }
                .buttonStyle(InstrumentQuietButtonStyle())
            }
            Text("应用后可在交付页导出；视频、字幕和配乐都是普通可编辑片段。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .fixedSize(horizontal: false, vertical: true)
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
    }

    private func themeUsedAssetNames(
        _ candidate: ThemeAssistantCandidate
    ) -> String? {
        let clips = candidate.sequence.tracks
            .filter { $0.kind == .video }
            .flatMap(\.clips)
        let names = Set(clips.map(\.assetID)).compactMap {
            candidate.assets[$0]?.lastPathComponent
        }
        guard !names.isEmpty else { return nil }
        return names.sorted().joined(separator: "、")
    }
}
