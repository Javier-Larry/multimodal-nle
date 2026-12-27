import SwiftUI

struct TimelinePane: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        VStack(spacing: 0) {
            if model.isInsideNestedSequence {
                breadcrumb
            }
            controls
            Divider().overlay(EditorPalette.stroke)
            TimelineCanvasRepresentable(model: model)
                .frame(minHeight: 220, maxHeight: .infinity)
        }
        .background(InstrumentColor.hideDeep.color)
    }

    private var breadcrumb: some View {
        HStack(spacing: 5) {
            Button {
                _ = model.returnToParentSequence()
            } label: {
                Label("返回", systemImage: "chevron.left")
                    .font(InstrumentTypography.caption)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("回到上一层序列")
            Divider().frame(height: 14)
            ForEach(Array(model.navigationPath.enumerated()), id: \.offset) { index, entry in
                if index > 0 {
                Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
                Button(entry.name) {
                    model.returnToSequence(entry.id)
                }
                .buttonStyle(.plain)
                .font(InstrumentTypography.caption)
                .fontWeight(
                    index == model.navigationPath.count - 1 ? .semibold : .regular
                )
                .foregroundStyle(
                    index == model.navigationPath.count - 1
                        ? InstrumentColor.mercury.color
                        : InstrumentColor.linen.color
                )
            }
            Spacer()
            Text("嵌套序列 · 画面按子序列内容实时合成")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(InstrumentColor.hideDeep.color)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                EditorToolTile(
                    icon: "cursorarrow",
                    title: "选择",
                    isActive: model.tool == .select
                ) {
                    model.tool = .select
                }
                EditorToolTile(
                    icon: "scissors",
                    title: "剃刀",
                    isActive: model.tool == .razor
                ) {
                    model.tool = .razor
                }
                EditorToolTile(
                    icon: "scissors.badge.ellipsis",
                    title: "分割",
                    isEnabled: model.selectedClip != nil
                ) {
                    model.splitSelectedClipAtPlayhead()
                }
                EditorToolTile(
                    icon: "trash",
                    title: "删除",
                    isEnabled: model.selectedClip != nil
                ) {
                    model.deleteSelectedClip()
                }
                Divider().frame(height: 28)
                EditorToolTile(
                    icon: "speedometer",
                    title: "变速",
                    isEnabled: model.selectedClip != nil
                ) {
                    model.focusInspector(.basic)
                }
                EditorToolTile(
                    icon: "point.3.connected.trianglepath.dotted",
                    title: "动画",
                    isActive: model.inspectorTab == .motion
                ) {
                    model.focusInspector(.motion)
                }
                EditorToolTile(
                    icon: "circle.grid.cross",
                    title: "调色",
                    isActive: model.inspectorTab == .color
                ) {
                    model.focusInspector(.color)
                }
                EditorToolTile(
                    icon: "person.crop.rectangle",
                    title: "抠像",
                    isActive: model.inspectorTab == .key
                ) {
                    model.focusInspector(.key)
                }
                EditorToolTile(
                    icon: "hexagon",
                    title: "遮罩",
                    isActive: model.inspectorTab == .mask
                ) {
                    model.focusInspector(.mask)
                }
                EditorToolTile(
                    icon: "rectangle.on.rectangle",
                    title: "转场",
                    isEnabled: model.canApplyTransition
                ) {
                    model.focusInspector(.basic)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(InstrumentColor.smoke.color)
                Text(hint)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .lineLimit(1)
                Spacer()
                Menu(model.operation.title) {
                    ForEach(TimelineDemoModel.Operation.allCases) { operation in
                        Button(operation.title) {
                            model.operation = operation
                        }
                    }
                }
                .controlSize(.small)
                .frame(width: 92)
                EditorIconButton(icon: "play.rectangle", title: "执行剪辑") {
                    model.apply()
                }
                Toggle("吸附", isOn: $model.snappingEnabled)
                    .toggleStyle(.checkbox)
                    .font(InstrumentTypography.caption)
                Image(systemName: "minus.magnifyingglass")
                    .foregroundStyle(EditorPalette.tertiaryText)
                Slider(value: $model.timelineZoom, in: 4...120)
                    .frame(width: 80)
                    .controlSize(.mini)
                    .tint(EditorPalette.accent)
                Image(systemName: "plus.magnifyingglass")
                    .foregroundStyle(EditorPalette.tertiaryText)
                Button {
                    model.extendTimeline()
                } label: {
                    Label("延长", systemImage: "arrow.right.to.line")
                        .font(InstrumentTypography.caption)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("时间轴右侧增加 60 秒")
                Menu("序列") {
                    Button("新建序列") {
                        model.createSequence()
                    }
                    Divider()
                    ForEach(model.sequenceInfos.filter { !$0.isCurrent }) { info in
                        Button("插入「\(info.name)」") {
                            model.insertNestedSequenceAtPlayhead(info.id)
                        }
                        .disabled(info.duration == .zero)
                    }
                }
                .controlSize(.small)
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
                .controlSize(.small)
            }
            .font(InstrumentTypography.caption)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(InstrumentColor.hideDeep.color)
    }

    private var hint: String {
        switch model.tool {
        case .razor:
            return "剃刀：点击片段内部切开"
        case .select:
            return "拖动片段移动，拖左右边缘修剪；右键更多操作"
        }
    }
}
