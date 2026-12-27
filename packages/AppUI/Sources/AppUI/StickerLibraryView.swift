import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum StickerCatalog {
    static var urls: [URL] {
        let nested = Bundle.module.urls(
            forResourcesWithExtension: "png",
            subdirectory: "Stickers"
        )
        let flattened = Bundle.module.urls(
            forResourcesWithExtension: "png",
            subdirectory: nil
        )
        return (nested?.isEmpty == false ? nested : flattened)?
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
    }
}

struct StickerLibraryView: View {
    @ObservedObject var model: TimelineDemoModel
    let onClose: () -> Void

    @State private var imported: [URL] = []

    private let columns = [
        GridItem(.adaptive(minimum: 62, maximum: 70), spacing: 8)
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(EditorPalette.stroke)
                .frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        InstrumentSectionTitle(title: "内置贴纸")
                        Button("导入 PNG…", action: importPNG)
                            .buttonStyle(InstrumentSecondaryButtonStyle())
                    }
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(StickerCatalog.urls, id: \.self) { url in
                            stickerButton(url: url)
                        }
                        ForEach(imported, id: \.self) { url in
                            stickerButton(url: url)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .instrumentSurface(
                        .panel,
                        cornerRadius: InstrumentMetric.radiusCard
                    )
                    Text(
                        "内置贴纸来自 Twemoji（CC-BY 4.0）。"
                            + "点击后作为 3 秒图片片段插入，可拖动/缩放/K 帧。"
                    )
                        .font(InstrumentTypography.caption)
                        .foregroundStyle(
                            InstrumentColor.linen.color.opacity(0.86)
                        )
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
        }
        .frame(width: 520, height: 520)
        .background(
            InstrumentSurfaceBackground(kind: .chassis, grain: true)
        )
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "face.smiling")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(InstrumentColor.mercury.color)
                .frame(width: 24, height: 24)
                .background(
                    InstrumentSurfaceBackground(
                        kind: .recessed,
                        cornerRadius: InstrumentMetric.radiusControl
                    )
                )
            Text("贴纸")
                .font(InstrumentTypography.title)
                .foregroundStyle(InstrumentColor.bone.color)
            Spacer()
            Button("关闭", action: onClose)
                .buttonStyle(InstrumentQuietButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(InstrumentColor.hideDeep.color)
    }

    private func stickerButton(url: URL) -> some View {
        Button {
            model.addSticker(from: url)
            onClose()
        } label: {
            Group {
                if let image = NSImage(contentsOf: url) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(InstrumentColor.smoke.color)
                }
            }
            .frame(width: 54, height: 54)
            .padding(4)
            .background(
                InstrumentSurfaceBackground(
                    kind: .recessed,
                    cornerRadius: 7
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        InstrumentColor.edgeLight.color(opacity: 0.28),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .help(url.deletingPathExtension().lastPathComponent)
    }

    private func importPNG() {
        let panel = NSOpenPanel()
        panel.title = "导入贴纸"
        panel.allowedContentTypes = [.png, .image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        imported.append(url)
        model.addSticker(from: url)
        onClose()
    }
}
