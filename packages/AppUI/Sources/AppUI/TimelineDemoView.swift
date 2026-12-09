import AppKit
import SwiftUI
import TimelineCore
import UniformTypeIdentifiers

/// Visible demo shell: controls on top, custom-drawn timeline in the middle,
/// status line at the bottom.
///
/// SwiftUI is the shell only. The timeline itself is an NSView because it is
/// the interactive hot path and will need scrolling, zooming, and frame-level
/// drawing later.
public struct TimelineDemoView: View {
    @StateObject private var model = TimelineDemoModel()

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            header
            separator
            controls
            preview
            TimelineCanvasRepresentable(model: model)
                .frame(height: max(198, model.canvasHeight))
                .padding(.top, 10)
            Spacer(minLength: 0)
            separator
            statusBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DemoPalette.background)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Multimodal NLE")
                    .font(.system(size: 15, weight: .semibold))
                Text("时间轴演示 · 由 L1 引擎真实执行")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("导入视频") {
                chooseVideo()
            }

            Button("标记") {
                model.addMarker(at: model.editTime)
            }
            .keyboardShortcut("m", modifiers: [])

            Button("清除标记") {
                model.removeMarkers(near: model.editTime)
            }

            Menu("轨道") {
                Button("添加视频轨") {
                    model.addTrack(.video)
                }
                Button("添加音频轨") {
                    model.addTrack(.audio)
                }
                Divider()
                Button(model.selectedTrack?.isMuted == true ? "取消静音" : "静音") {
                    model.toggleTrackMuted()
                }
                Button(model.selectedTrack?.isHidden == true ? "显示轨道" : "隐藏轨道") {
                    model.toggleTrackHidden()
                }
                Button(model.selectedTrack?.isLocked == true ? "解锁轨道" : "锁定轨道") {
                    model.toggleTrackLocked()
                }
                Divider()
                Button("删除当前轨道", role: .destructive) {
                    model.removeSelectedTrack()
                }
            }

            Button("撤销") {
                model.undo()
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!model.canUndo)

            Button("重做") {
                model.redo()
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!model.canRedo)

            Button("重置") {
                model.reset()
            }
            .keyboardShortcut("r", modifiers: .command)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Picker("工具", selection: $model.tool) {
                    ForEach(TimelineDemoModel.CanvasTool.allCases) { tool in
                        Text(tool.title).tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 110)

                Picker("操作", selection: $model.operation) {
                    ForEach(TimelineDemoModel.Operation.allCases) { operation in
                        Text(operation.title).tag(operation)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 320)

                Text(editTimeText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 92, alignment: .leading)

                Spacer()

                Button("执行") {
                    model.apply()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .keyboardShortcut(.return, modifiers: [])
            }

            HStack(spacing: 6) {
                Image(systemName: "cursorarrow.click")
                Text(model.tool == .razor ? model.tool.hint : model.operation.hint)
                Spacer()
                Text(currentTrackText)
                    .foregroundStyle(.tertiary)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var preview: some View {
        PlayerSurface(player: model.playback.player)
            .overlay {
                if let message = model.previewMessage {
                    VStack(spacing: 8) {
                        Image(systemName: "film.stack")
                            .font(.system(size: 22))
                        Text(message)
                            .multilineTextAlignment(.center)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(16)
                    .background(
                        Color.black.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                }
            }
            .frame(height: 230)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(0.08))
            )
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
    }

    private func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = "导入视频"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.importVideo(from: url) }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.statusIsError ? Color.red : Color.green)
                .frame(width: 6, height: 6)
            Text(model.statusMessage)
                .font(.system(size: 11))
                .foregroundStyle(model.statusIsError ? Color.red : Color.white.opacity(0.75))
            Spacer()
            Text(model.selectedClipDescription)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            Text("·")
                .foregroundStyle(.tertiary)
            Text(model.projectSummary)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 1)
    }

    private var editTimeText: String {
        String(format: "编辑点 %.1fs", model.editTime)
    }

    private var currentTrackText: String {
        guard let track = model.selectedTrack else { return "无轨道" }
        let label = TrackLabeling.label(for: track, in: model.tracks)
        return "当前：\(label) · \(TrackLabeling.subtitle(for: track))"
    }
}

private enum DemoPalette {
    static let background = Color(red: 0.067, green: 0.071, blue: 0.086)
}
