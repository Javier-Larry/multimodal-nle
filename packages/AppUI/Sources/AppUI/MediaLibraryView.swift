import SwiftUI
import TimelineCore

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
