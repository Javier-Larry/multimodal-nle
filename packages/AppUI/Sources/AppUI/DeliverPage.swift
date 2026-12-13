import AppKit
import RenderPipeline
import SwiftUI
import TimelineCore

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
        .background(EditorPalette.background)
        .onChange(of: preset) { _, newPreset in
            outputURL = DeliverPage.adjustExtension(
                outputURL,
                for: newPreset
            )
        }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("渲染设置")
                    .font(.system(size: 12, weight: .semibold))
                Picker("预设", selection: $preset) {
                    ForEach(ExportPreset.allCases, id: \.self) { preset in
                        Text(preset.editorTitle).tag(preset)
                    }
                }
                .pickerStyle(.menu)
                labeled("格式", value: codecTitle)
                labeled("分辨率", value: "\(preset.width) × \(preset.height)")
                labeled("帧率", value: frameRateTitle)
                labeled("编码", value: preset == .proResArchive ? "ProRes 422" : "H.264")
                VStack(alignment: .leading, spacing: 4) {
                    Text("输出")
                        .font(.system(size: 10))
                        .foregroundStyle(EditorPalette.secondaryText)
                    Text(outputURL.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(EditorPalette.tertiaryText)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Button("选择位置…") {
                        chooseOutput()
                    }
                    .controlSize(.small)
                }
                HStack {
                    Button("开始导出") {
                        Task { await model.exportMovie(to: outputURL, preset: preset) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(EditorPalette.accent)
                    .disabled(model.isExporting || model.mediaAssets.isEmpty)
                    Button("加入队列") {
                        model.enqueueExport(to: outputURL, preset: preset)
                    }
                    .controlSize(.small)
                    .disabled(model.mediaAssets.isEmpty)
                    if model.isExporting {
                        Button("取消", role: .destructive) {
                            model.cancelExport()
                        }
                        .controlSize(.small)
                    }
                }
                if !model.queuedRenderJobs.isEmpty {
                    Button("开始队列（\(model.queuedRenderJobs.count)）") {
                        Task { await model.processRenderQueue() }
                    }
                    .controlSize(.small)
                    .disabled(model.isExporting)
                }
                if model.mediaAssets.isEmpty {
                    InspectorHint("先导入真实视频，示例时间轴不能导出。")
                }
            }
            .padding(14)
        }
        .background(EditorPalette.panel)
    }

    private var summary: some View {
        VStack(spacing: 12) {
            PlayerSurface(player: model.playback.player)
                .frame(height: 300)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            TransportBar(model: model)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.currentSequence?.name ?? "未命名序列")
                    .font(.system(size: 13, weight: .semibold))
                Text(model.projectSummary)
                    .font(.system(size: 11))
                    .foregroundStyle(EditorPalette.secondaryText)
                if model.isExporting {
                    ProgressView(value: model.exportProgress)
                        .tint(EditorPalette.accent)
                    Text("\(Int(model.exportProgress * 100))%")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(EditorPalette.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
        }
        .padding(16)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("导出历史")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(spacing: 8) {
                    if model.renderJobs.isEmpty {
                        InspectorHint("还没有导出任务。")
                            .padding(12)
                    }
                    ForEach(model.renderJobs) { job in
                        jobRow(job)
                    }
                }
                .padding(10)
            }
        }
        .background(EditorPalette.panel)
    }

    private func jobRow(_ job: RenderJob) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: statusIcon(job.status))
                    .foregroundStyle(statusColor(job.status))
                Text(job.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                Spacer()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([job.url])
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .disabled(job.status != .done)
            }
            if job.status == .exporting {
                ProgressView(value: job.progress)
                    .tint(EditorPalette.accent)
            } else if let message = job.message {
                Text(message)
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6).fill(EditorPalette.panelRaised)
        )
    }

    private func labeled(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.secondaryText)
            Spacer()
            Text(value)
                .font(.system(size: 10, design: .monospaced))
        }
    }

    private var codecTitle: String {
        preset == .proResArchive ? "ProRes 422 (.mov)" : "H.264 (.mp4)"
    }

    private var frameRateTitle: String {
        "\(model.project.frameRate.num)/\(model.project.frameRate.den) fps"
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
            EditorPalette.secondaryText
        case .exporting:
            EditorPalette.accent
        case .done:
            .green
        case .failed:
            .red
        case .cancelled:
            .orange
        }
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
