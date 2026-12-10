import SwiftUI

struct TimelinePane: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider().overlay(EditorPalette.stroke)
            TimelineCanvasRepresentable(model: model)
                .frame(minHeight: 220, maxHeight: .infinity)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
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
                .frame(width: 300)

                Text(String(format: "编辑点 %.2fs", model.editTime))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(EditorPalette.secondaryText)

                Spacer()

                Button("执行") { model.apply() }
                    .buttonStyle(.borderedProminent)
                    .tint(EditorPalette.accent)
                    .keyboardShortcut(.return, modifiers: [])
            }
            .controlSize(.small)

            HStack(spacing: 8) {
                Image(systemName: "cursorarrow.click")
                Text(model.tool == .razor ? model.tool.hint : model.operation.hint)
                    .foregroundStyle(EditorPalette.secondaryText)
                    .lineLimit(1)
                Spacer()
                Toggle("吸附", isOn: $model.snappingEnabled)
                    .toggleStyle(.checkbox)
                Image(systemName: "minus.magnifyingglass")
                    .foregroundStyle(EditorPalette.tertiaryText)
                Slider(value: $model.timelineZoom, in: 4...120)
                    .frame(width: 84)
                    .controlSize(.mini)
                    .tint(EditorPalette.accent)
                Image(systemName: "plus.magnifyingglass")
                    .foregroundStyle(EditorPalette.tertiaryText)
                Button("标记") { model.addMarker(at: model.editTime) }
                    .keyboardShortcut("m", modifiers: [])
                trackMenu
            }
            .font(.system(size: 10))
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var trackMenu: some View {
        Menu("轨道") {
            Button("添加视频轨") { model.addTrack(.video) }
            Button("添加音频轨") { model.addTrack(.audio) }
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
    }

}
