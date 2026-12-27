// swiftlint:disable file_length
import AppKit
import RenderPipeline
import SwiftUI
import TimelineCore

// swiftlint:disable:next type_body_length
struct DeliverPage: View {
    @ObservedObject var model: TimelineDemoModel
    @State private var preset: ExportPreset = .youtube
    @State private var outputURL: URL = DeliverPage.defaultOutputURL()

    var body: some View {
        HSplitView {
            settings
                .frame(minWidth: 300, idealWidth: 330, maxWidth: 380)
            summary
                .frame(minWidth: 460)
            history
                .frame(minWidth: 300, idealWidth: 340, maxWidth: 400)
        }
        .background(InstrumentColor.desk.color)
        .onChange(of: preset) { _, newPreset in
            outputURL = DeliverPage.adjustExtension(
                outputURL,
                for: newPreset
            )
        }
    }

    // MARK: - Preflight sheet

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelHeader(
                eyebrow: "PREFLIGHT",
                title: "渲染设置",
                horizontalPadding: 14
            ) {
                InstrumentTag(
                    title: model.mediaAssets.isEmpty ? "待导入素材" : "可导出",
                    tint: model.mediaAssets.isEmpty
                        ? InstrumentColor.warning
                        : InstrumentColor.success,
                    icon: model.mediaAssets.isEmpty
                        ? "exclamationmark.triangle"
                        : "checkmark"
                )
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("预设", selection: $preset) {
                        ForEach(ExportPreset.allCases, id: \.self) { preset in
                            Text(preset.editorTitle).tag(preset)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .font(InstrumentTypography.caption)
                    specSheet
                    outputSection
                    actionRow
                    if !model.queuedRenderJobs.isEmpty {
                        Button("开始队列（\(model.queuedRenderJobs.count)）") {
                            Task { await model.processRenderQueue() }
                        }
                        .buttonStyle(InstrumentSecondaryButtonStyle())
                        .disabled(model.isExporting)
                    }
                    if model.mediaAssets.isEmpty {
                        InspectorHint("先导入真实视频，示例时间轴不能导出。")
                    }
                }
                .padding(14)
            }
        }
        .background(InstrumentSurfaceBackground(kind: .panel))
    }

    private var specSheet: some View {
        VStack(spacing: 0) {
            specRow("格式", codecTitle)
            specDivider
            specRow("分辨率", "\(preset.width) × \(preset.height)")
            specDivider
            specRow("帧率", frameRateTitle)
            specDivider
            specRow("编码", preset == .proResArchive ? "ProRes 422" : "H.264")
        }
        .background(
            InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 6)
        )
    }

    private var specDivider: some View {
        Rectangle()
            .fill(InstrumentColor.edgeLight.color(opacity: 0.22))
            .frame(height: 1)
            .padding(.horizontal, 9)
    }

    private func specRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
            Spacer(minLength: 0)
            Text(value)
                .font(InstrumentTypography.readout)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
    }

    private var outputSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("输出")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
            Text(outputURL.path)
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.bone.color.opacity(0.88))
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 6)
                )
            Button("选择位置…") {
                chooseOutput()
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button("开始导出") {
                Task { await model.exportMovie(to: outputURL, preset: preset) }
            }
            .buttonStyle(InstrumentPrimaryButtonStyle())
            .disabled(model.isExporting || model.mediaAssets.isEmpty)
            Button("加入队列") {
                model.enqueueExport(to: outputURL, preset: preset)
            }
            .buttonStyle(InstrumentSecondaryButtonStyle())
            .disabled(model.mediaAssets.isEmpty)
            if model.isExporting {
                Button("取消", role: .destructive) {
                    model.cancelExport()
                }
                .buttonStyle(InstrumentSecondaryButtonStyle())
            }
        }
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(spacing: 12) {
            monitor
            TransportBar(model: model)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.currentSequence?.name ?? "未命名序列")
                    .font(InstrumentTypography.title)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
                Text(model.projectSummary)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .fixedSize(horizontal: false, vertical: true)
                if model.isExporting {
                    exportProgress
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(InstrumentSurfaceBackground(kind: .chassis))
    }

    private var monitor: some View {
        let screenShape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        let housingShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return PlayerSurface(player: model.playback.player)
            .frame(height: 300)
            .background(InstrumentColor.glassDeep.color)
            .clipShape(screenShape)
            .overlay {
                screenShape.strokeBorder(
                    InstrumentColor.silverLo.color(opacity: 0.34),
                    lineWidth: 1
                )
            }
            .padding(7)
            .background(
                InstrumentSurfaceBackground(kind: .recessed, cornerRadius: 12)
            )
            .overlay {
                housingShape.strokeBorder(
                    InstrumentColor.edgeLight.color(opacity: 0.32),
                    lineWidth: 1
                )
            }
    }

    private var exportProgress: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                InstrumentLamp(
                    color: InstrumentColor.cadmium,
                    isOn: true,
                    size: 5
                )
                Text("导出中")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                Spacer(minLength: 0)
                Text("\(Int(model.exportProgress * 100))%")
                    .font(InstrumentTypography.readout)
                    .foregroundStyle(InstrumentColor.bone.color)
            }
            ProgressView(value: model.exportProgress)
                .tint(InstrumentColor.cadmium.color)
        }
    }

    // MARK: - Flight log

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelHeader(eyebrow: "FLIGHT LOG", title: "导出历史") {
                InstrumentTag(
                    title: "\(model.renderJobs.count) 条记录",
                    tint: InstrumentColor.linen
                )
            }
            ScrollView {
                VStack(spacing: 8) {
                    if model.renderJobs.isEmpty {
                        InspectorHint("还没有导出任务。")
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(model.renderJobs) { job in
                        jobRow(job)
                    }
                }
                .padding(10)
            }
        }
        .background(InstrumentSurfaceBackground(kind: .panel))
    }

    // swiftlint:disable:next function_body_length
    private func jobRow(_ job: RenderJob) -> some View {
        let lamp = statusLamp(job.status)
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                InstrumentLamp(color: lamp.color, isOn: lamp.isOn, size: 6)
                Image(systemName: statusIcon(job.status))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor(job.status))
                    .frame(width: 14)
                Text(job.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(InstrumentColor.bone.color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(statusTitle(job.status))
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .foregroundStyle(statusColor(job.status))
                    .lineLimit(1)
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([job.url])
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .disabled(job.status != .done)
                .help("在访达中显示")
                .accessibilityLabel("在访达中显示")
            }
            Text(job.preset.editorTitle)
                .font(InstrumentTypography.mono(9))
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            if job.status == .exporting {
                HStack(spacing: 8) {
                    ProgressView(value: job.progress)
                        .tint(InstrumentColor.cadmium.color)
                    Text("\(Int(job.progress * 100))%")
                        .font(InstrumentTypography.readoutSmall)
                        .foregroundStyle(InstrumentColor.linen.color)
                        .frame(width: 32, alignment: .trailing)
                }
            } else if let message = job.message {
                Text(message)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(messageColor(job.status))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .background(shape.fill(InstrumentColor.hideRaised.color))
        .overlay {
            shape.strokeBorder(
                job.status == .exporting
                    ? InstrumentColor.cadmium.color(opacity: 0.38)
                    : InstrumentColor.edgeLight.color(opacity: 0.26),
                lineWidth: 1
            )
        }
    }

    private func panelHeader<Accessory: View>(
        eyebrow: String,
        title: String,
        horizontalPadding: CGFloat = 12,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(title)
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text(eyebrow)
                    .font(InstrumentTypography.mono(9, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(InstrumentColor.smoke.color)
            }
            Spacer(minLength: 0)
            accessory()
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, 6)
        .background(InstrumentColor.hideDeep.color)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
        }
    }

    private func statusTitle(_ status: RenderJob.Status) -> String {
        switch status {
        case .queued:
            "排队中"
        case .exporting:
            "导出中"
        case .done:
            "已完成"
        case .failed:
            "失败"
        case .cancelled:
            "已取消"
        }
    }

    private func statusLamp(
        _ status: RenderJob.Status
    ) -> (color: InstrumentRGB, isOn: Bool) {
        switch status {
        case .queued:
            (InstrumentColor.silver, false)
        case .exporting:
            (InstrumentColor.cadmium, true)
        case .done:
            (InstrumentColor.success, true)
        case .failed:
            (InstrumentColor.danger, true)
        case .cancelled:
            (InstrumentColor.warning, true)
        }
    }

    private func statusIcon(_ status: RenderJob.Status) -> String {
        switch status {
        case .queued:
            "clock"
        case .exporting:
            "arrow.triangle.2.circlepath"
        case .done:
            "checkmark.circle.fill"
        case .failed:
            "xmark.circle.fill"
        case .cancelled:
            "slash.circle"
        }
    }

    private func statusColor(_ status: RenderJob.Status) -> Color {
        switch status {
        case .queued:
            InstrumentColor.smoke.color
        case .exporting:
            InstrumentColor.cadmium.color
        case .done:
            InstrumentColor.success.color
        case .failed:
            InstrumentColor.danger.color
        case .cancelled:
            InstrumentColor.warning.color
        }
    }

    private func messageColor(_ status: RenderJob.Status) -> Color {
        switch status {
        case .queued, .exporting:
            InstrumentColor.linen.color
        case .done:
            InstrumentColor.phosphor.color(opacity: 0.88)
        case .failed:
            InstrumentColor.danger.color
        case .cancelled:
            InstrumentColor.warning.color
        }
    }

    private var codecTitle: String {
        preset == .proResArchive ? "ProRes 422 (.mov)" : "H.264 (.mp4)"
    }

    private var frameRateTitle: String {
        "\(model.project.frameRate.num)/\(model.project.frameRate.den) fps"
    }

    private func chooseOutput() {
        let panel = NSSavePanel()
        panel.title = "导出成片"
        panel.nameFieldStringValue = outputURL.lastPathComponent
        panel.allowedContentTypes = preset == .proResArchive
            ? [.quickTimeMovie]
            : [.mpeg4Movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        outputURL = url
        // The chosen extension must match the selected codec.
        if preset == .proResArchive {
            preset = .proResArchive
        }
    }

    private static func adjustExtension(
        _ url: URL,
        for preset: ExportPreset
    ) -> URL {
        let extensionName = preset == .proResArchive ? "mov" : "mp4"
        guard url.pathExtension.lowercased() != extensionName else {
            return url
        }
        return url.deletingPathExtension().appendingPathExtension(extensionName)
    }

    private static func defaultOutputURL() -> URL {
        let directory = FileManager.default.urls(
            for: .moviesDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return directory.appendingPathComponent("MultimodalNLE.mp4")
    }
}
