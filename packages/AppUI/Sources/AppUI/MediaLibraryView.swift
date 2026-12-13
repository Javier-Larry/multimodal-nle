import AppKit
import RenderPipeline
import SwiftUI
import TimelineCore
import UniformTypeIdentifiers

struct MediaLibraryView: View {
    @ObservedObject var model: TimelineDemoModel
    let onImport: () -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !model.missingAssetRefs.isEmpty {
                        missingSection
                        Divider().overlay(EditorPalette.stroke)
                    }
                    sequencesSection
                    Divider().overlay(EditorPalette.stroke)
                    if model.mediaAssets.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(model.mediaAssets) { asset in
                                assetCard(asset)
                            }
                        }
                    }
                }
                .padding(10)
            }
            Spacer(minLength: 0)
            projectInfo
        }
        .background(EditorPalette.panel)
    }

    private var header: some View {
        HStack {
            Text("媒体池")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button(action: onImport) {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .help("导入视频")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var missingSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("缺失素材")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
            ForEach(model.missingAssetRefs, id: \.id) { reference in
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.folder")
                        .foregroundStyle(.orange)
                    Text(reference.displayName)
                        .font(.system(size: 10))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button("重新链接…") {
                        relink(reference)
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 9))
                }
            }
            Text("工程记录的文件已移动或删除，重新链接后所有片段保持不变。")
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func relink(_ reference: AssetReference) {
        let panel = NSOpenPanel()
        panel.title = "重新链接 \(reference.displayName)"
        panel.allowedContentTypes = [.movie, .image, .audiovisualContent]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await model.relinkAsset(reference.id, to: url)
        }
    }

    private var sequencesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("序列")
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Button {
                    model.createSequence()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("新建序列")
            }
            ForEach(model.sequenceInfos) { info in
                sequenceRow(info)
            }
            if model.sequenceInfos.count == 1 {
                Text("把序列插进当前时间轴即可复用整段剪辑；双击子序列片段进入编辑。")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sequenceRow(_ info: SequenceInfo) -> some View {
        HStack(spacing: 6) {
            Image(systemName: info.isCurrent ? "rectangle.stack.fill" : "rectangle.stack")
                .font(.system(size: 11))
                .foregroundStyle(info.isCurrent ? EditorPalette.accent : EditorPalette.tertiaryText)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.name)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                Text("\(info.clipCount) 片段 · \(info.durationText)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(EditorPalette.tertiaryText)
            }
            Spacer(minLength: 2)
            if info.isCurrent {
                Text("编辑中")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(EditorPalette.accent)
            } else {
                Button("插入") {
                    model.insertNestedSequenceAtPlayhead(info.id)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 9))
                .help("在当前播放头位置插入嵌套序列")
                Button("打开") {
                    model.enterSequence(info.id)
                }
                .buttonStyle(.borderless)
                .font(.system(size: 9))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(info.isCurrent
                    ? EditorPalette.accent.opacity(0.14)
                    : Color.white.opacity(0.035))
        )
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("示例时间轴")
                .font(.system(size: 11, weight: .medium))
            Text("示例片段没有真实素材。导入视频后，时间轴会换成可播放、可导出的媒体。")
                .font(.system(size: 10))
                .foregroundStyle(EditorPalette.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button("导入视频…", action: onImport)
                .controlSize(.small)
                .padding(.top, 2)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.04))
        )
    }

    private func assetCard(_ asset: TimelineDemoModel.MediaAssetInfo) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Group {
                if let url = model.assetURLs[asset.id] {
                    MediaThumbnailView(url: url)
                } else {
                    Color.black.opacity(0.4)
                }
            }
            .frame(height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.white.opacity(0.06))
            )
            Text(asset.name)
                .font(.system(size: 10))
                .lineLimit(1)
                .truncationMode(.middle)
            if let duration = model.assetDurations[asset.id] {
                Text(String(format: "%.2fs", Double(duration.num) / Double(duration.den)))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(EditorPalette.tertiaryText)
            }
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.035))
        )
        .onTapGesture(count: 2) {
            model.appendAssetToTimeline(asset.id)
        }
        .onDrag {
            NSItemProvider(object: asset.id.description as NSString)
        }
        .contextMenu {
            Button("加到时间轴末尾") {
                model.appendAssetToTimeline(asset.id)
            }
        }
        .help("拖到时间轴，或双击追加到末尾")
    }

    private var projectInfo: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("工程")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(EditorPalette.secondaryText)
            Text(model.projectURL?.lastPathComponent ?? "未保存工程")
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(model.videoTracks.count) 视频轨 · \(model.audioTracks.count) 音频轨")
            Text(String(format: "编辑点 %.2fs", model.editTime))
        }
        .font(.system(size: 10))
        .foregroundStyle(EditorPalette.tertiaryText)
        .padding(12)
    }
}
