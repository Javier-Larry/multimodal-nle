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
        GridItem(.adaptive(minimum: 54, maximum: 70), spacing: 8)
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("内置贴纸")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(EditorPalette.secondaryText)
                        Spacer()
                        Button("导入 PNG…", action: importPNG)
                            .controlSize(.small)
                    }
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(StickerCatalog.urls, id: \.self) { url in
                            stickerButton(url: url)
                        }
                        ForEach(imported, id: \.self) { url in
                            stickerButton(url: url)
                        }
                    }
                    Text("内置贴纸来自 Twemoji（CC-BY 4.0）。点击后作为 3 秒图片片段插入，可拖动/缩放/K 帧。")
                        .font(.system(size: 9))
                        .foregroundStyle(EditorPalette.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
        }
        .frame(width: 520, height: 520)
        .background(EditorPalette.background)
    }

    private var header: some View {
        HStack {
            Image(systemName: "face.smiling")
                .foregroundStyle(EditorPalette.accent)
            Text("贴纸")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button("关闭", action: onClose)
        }
        .padding(12)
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
                }
            }
            .frame(width: 54, height: 54)
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.white.opacity(0.05))
            )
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
