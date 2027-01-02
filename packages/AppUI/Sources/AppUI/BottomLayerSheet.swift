import AutoEdit
import RenderPipeline
import SwiftUI

/// Sheet listing the native (non-LLM) bottom-layer capabilities. Every row is
/// a real action: exports write through the same render pipeline and writers
/// used by the CLI and the tests, not placeholders.
struct BottomLayerSheet: View {
    @ObservedObject var model: TimelineDemoModel
    @StateObject private var controller = BottomLayerController()
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("能力中心")
                        .font(InstrumentTypography.title)
                        .foregroundStyle(InstrumentColor.bone.color)
                    Text("HDR / 剪辑交换 · Lottie · 字幕与去词 · 降噪 · 同步/说话人 · 本机语义素材库")
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.linen.color)
                }
                Spacer()
                if controller.isBusy { ProgressView().controlSize(.small) }
                Button("关闭", action: onClose)
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            Text(controller.message)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(9)
                .background(InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 6))
                .textSelection(.enabled)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    semanticSection
                    deliverySection
                    mediaSection
                }
            }
        }
        .padding(18)
        .frame(minWidth: 700, idealWidth: 760, minHeight: 580, idealHeight: 640)
        .background(InstrumentColor.desk.color)
        .onDisappear { controller.shutdown() }
    }

    private var semanticSection: some View {
        card("本机语义素材库", "索引已导入素材并搜索画面/口播；转写按当前剪辑时间线映射。") {
            HStack(spacing: 8) {
                Button("索引全部素材") { controller.indexLibrary(model) }
                    .buttonStyle(InstrumentPrimaryButtonStyle())
                Button("时间线转写文字") { controller.loadTranscript(model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                Spacer()
            }
            HStack(spacing: 8) {
                Button("生成字幕到时间线") { controller.addCaptionsToTimeline(model) }
                    .buttonStyle(InstrumentPrimaryButtonStyle())
                TextField("要删除的转写文字（精确匹配）", text: $controller.removalText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { controller.removeTranscriptWordsFromTimeline(model) }
                Button("删除转写文字") { controller.removeTranscriptWordsFromTimeline(model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            HStack(spacing: 8) {
                TextField("语义搜索，例如：城市夜景", text: $controller.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { controller.searchLibrary(model) }
                Button("搜索素材") { controller.searchLibrary(model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            if !controller.searchResults.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(controller.searchResults, id: \.self) { line in
                        Text(line).font(InstrumentTypography.caption)
                    }
                }
                .textSelection(.enabled)
            }
            if !controller.transcriptText.isEmpty {
                ScrollView {
                    Text(controller.transcriptText)
                        .font(InstrumentTypography.readoutSmall)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 130)
                .padding(8)
                .background(InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 6))
            }
        }
    }

    private var deliverySection: some View {
        card("高级交付", "HDR 走 HEVC Main10 + BT.2020；XML 供 Final Cut Pro / Premiere 导入。") {
            HStack(spacing: 10) {
                Picker("HDR 曲线", selection: $controller.hdrTransfer) {
                    Text("HLG").tag(HDRTransferFunction.hlg)
                    Text("PQ").tag(HDRTransferFunction.pq)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
                Text("宽").font(InstrumentTypography.caption)
                TextField("宽", value: $controller.hdrWidth, format: .number)
                    .frame(width: 58)
                Text("高").font(InstrumentTypography.caption)
                TextField("高", value: $controller.hdrHeight, format: .number)
                    .frame(width: 58)
                Button("导出 HDR .mov") { controller.exportHDR(from: model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            HStack(spacing: 8) {
                Button("导出 Final Cut Pro FCPXML") { controller.exportXML(from: model, fcpxml: true) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("导出 Premiere XMEML") { controller.exportXML(from: model, fcpxml: false) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
        }
    }

    private var audioAssetOptions: [MediaAsset] {
        model.bottomLayerAssets().filter { $0.kind != .image }
    }

    private var mediaSection: some View {
        card("音频与动效", "降噪可只导出 WAV，或插入新「降噪音频」轨（保留原片段）；Lottie 渲染为透明 ProRes 4444 .mov。") {
            HStack(spacing: 8) {
                Button("降噪选中片段的音频") { controller.denoiseCurrentAudio(from: model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("降噪并插入新音轨") { controller.denoiseAndInsertTrack(model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("渲染 Lottie JSON 为 .mov") { controller.renderLottie() }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            HStack(spacing: 8) {
                Picker("参考音频", selection: $controller.syncReferenceAsset) {
                    ForEach(audioAssetOptions, id: \.id) { asset in
                        Text(asset.url.lastPathComponent).tag(asset.id.description)
                    }
                }
                .frame(maxWidth: 220)
                Picker("目标音频", selection: $controller.syncTargetAsset) {
                    ForEach(audioAssetOptions, id: \.id) { asset in
                        Text(asset.url.lastPathComponent).tag(asset.id.description)
                    }
                }
                .frame(maxWidth: 220)
                Button("分析音画同步") { controller.analyzeAudioSync(model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
                Button("分析说话人") { controller.diarizeTimeline(model) }
                    .buttonStyle(InstrumentSecondaryButtonStyle())
            }
            if audioAssetOptions.count < 2 {
                Text("导入至少两个音视频素材后可分析音画同步；说话人分析只处理当前时间线引用的素材。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
            }
        }
    }

    private func card(
        _ title: String,
        _ detail: String,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text(detail)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(InstrumentSurfaceBackground(kind: .panel, cornerRadius: 8))
    }
}
