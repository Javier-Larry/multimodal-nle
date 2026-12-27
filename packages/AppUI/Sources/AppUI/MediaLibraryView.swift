import AppKit
import RenderPipeline
import SwiftUI
import TimelineCore
import UniformTypeIdentifiers

/// Media pool: flat hide cards on a chassis panel. Thumbnails are always real
/// frames from the user's media; the current sequence is marked in mercury.
struct MediaLibraryView: View { // swiftlint:disable:this type_body_length
    @ObservedObject var model: TimelineDemoModel
    let onImport: () -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 130, maximum: 170), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            InstrumentStitchedLine(opacity: 0.36)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !model.missingAssetRefs.isEmpty {
                        missingSection
                        hairline
                    }
                    sequencesSection
                    hairline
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
                .padding(12)
            }
            Spacer(minLength: 0)
            projectInfo
        }
        .instrumentSurface(.chassis)
    }

    private var hairline: some View {
        Rectangle()
            .fill(InstrumentColor.edgeLight.color(opacity: 0.26))
            .frame(height: 1)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("媒体池")
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
            Spacer(minLength: 0)
            if !model.mediaAssets.isEmpty {
                Text("\(model.mediaAssets.count) 项")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(1)
            }
            Button(action: onImport) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(InstrumentQuietButtonStyle())
            .help("导入视频")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var missingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                InstrumentLamp(color: InstrumentColor.warning, isOn: true, size: 6)
                Text("缺失素材")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.warning.color)
                Spacer(minLength: 0)
                Text("\(model.missingAssetRefs.count)")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.warning.color.opacity(0.8))
            }
            ForEach(model.missingAssetRefs, id: \.id) { reference in
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.folder")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(InstrumentColor.warning.color)
                    Text(reference.displayName)
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(InstrumentColor.bone.color)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button("重新链接…") {
                        relink(reference)
                    }
                    .buttonStyle(InstrumentQuietButtonStyle())
                    .help("重新链接 \(reference.displayName)")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .instrumentSurface(.recessed, cornerRadius: InstrumentMetric.radiusControl)
                .overlay {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusControl,
                        style: .continuous
                    )
                    .strokeBorder(InstrumentColor.warning.color(opacity: 0.2), lineWidth: 1)
                }
            }
            Text("工程记录的文件已移动或删除，重新链接后所有片段保持不变。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(3)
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
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 6) {
                Text("序列")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Spacer(minLength: 0)
                Button {
                    model.createSequence()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 15, height: 15)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("新建序列")
            }
            ForEach(model.sequenceInfos) { info in
                sequenceRow(info)
            }
            if model.sequenceInfos.count == 1 {
                Text("把序列插进当前时间轴即可复用整段剪辑；双击子序列片段进入编辑。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // swiftlint:disable:next function_body_length
    private func sequenceRow(_ info: SequenceInfo) -> some View {
        HStack(spacing: 7) {
            Image(systemName: info.isCurrent ? "rectangle.stack.fill" : "rectangle.stack")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(
                    info.isCurrent
                        ? InstrumentColor.mercury.color
                        : InstrumentColor.smoke.color
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name)
                    .font(
                        InstrumentTypography.body.weight(
                            info.isCurrent ? .semibold : .medium
                        )
                    )
                    .foregroundStyle(
                        info.isCurrent
                            ? InstrumentColor.bone.color
                            : InstrumentColor.linen.color
                    )
                    .lineLimit(1)
                Text("\(info.clipCount) 片段 · \(info.durationText)")
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            if info.isCurrent {
                InstrumentTag(title: "编辑中", tint: InstrumentColor.mercury)
            } else {
                Button("插入") {
                    model.insertNestedSequenceAtPlayhead(info.id)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
                .help("在当前播放头位置插入嵌套序列")
                Button("打开") {
                    model.enterSequence(info.id)
                }
                .buttonStyle(InstrumentQuietButtonStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .instrumentSurface(info.isCurrent ? .raised : .panel, cornerRadius: 7)
        .overlay {
            if info.isCurrent {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        InstrumentColor.mercury.color(opacity: 0.42),
                        lineWidth: 1
                    )
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("示例时间轴")
                .font(InstrumentTypography.section)
                .foregroundStyle(InstrumentColor.bone.color)
            Text("示例片段没有真实素材。导入视频后，时间轴会换成可播放、可导出的媒体。")
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.linen.color)
                .fixedSize(horizontal: false, vertical: true)
            Button("导入视频…", action: onImport)
                .buttonStyle(InstrumentSecondaryButtonStyle())
                .padding(.top, 2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentSurface(.recessed, cornerRadius: InstrumentMetric.radiusCard)
    }

    private func assetCard(_ asset: TimelineDemoModel.MediaAssetInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let url = model.assetURLs[asset.id] {
                    MediaThumbnailView(url: url)
                } else {
                    Rectangle()
                        .fill(InstrumentColor.recess.color)
                        .overlay {
                            Image(systemName: "film")
                                .font(.system(size: 16))
                                .foregroundStyle(InstrumentColor.smoke.color)
                        }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(InstrumentColor.bezel.color, lineWidth: 1)
            }
            Text(asset.name)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
                .truncationMode(.middle)
            if let duration = model.assetDurations[asset.id] {
                Text(String(format: "%.2fs", Double(duration.num) / Double(duration.den)))
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(1)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .instrumentSurface(.raised, cornerRadius: InstrumentMetric.radiusCard)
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
                .font(InstrumentTypography.caption.weight(.semibold))
                .foregroundStyle(InstrumentColor.smoke.color)
            Text(model.projectURL?.lastPathComponent ?? "未保存工程")
                .font(InstrumentTypography.body)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(model.videoTracks.count) 视频轨 · \(model.audioTracks.count) 音频轨")
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
            Text(String(format: "编辑点 %.2fs", model.editTime))
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .instrumentSurface(.recessed)
    }
}
