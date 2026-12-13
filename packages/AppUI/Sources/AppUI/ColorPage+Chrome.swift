import RenderPipeline
import SwiftUI
import TimelineCore

extension ColorPage {
    var clipStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("片段")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.videoTracks.flatMap(\.clips), id: \.id) { clip in
                        clipCard(clip)
                    }
                }
                .padding(8)
            }
        }
        .background(EditorPalette.panel)
    }

    func clipCard(_ clip: Clip) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let url = model.assetURLs[clip.assetID] {
                    MediaThumbnailView(
                        url: url,
                        time: Double(clip.sourceRange.start.num)
                            / Double(clip.sourceRange.start.den)
                    )
                } else {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(EditorPalette.panelRaised)
                        .overlay(
                            Image(systemName: "film")
                                .foregroundStyle(EditorPalette.tertiaryText)
                        )
                }
            }
            .frame(height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(String(format: "%.2fs", Double(clip.destRange.start.num) / Double(clip.destRange.start.den)))
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(EditorPalette.tertiaryText)
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    clip.id == model.selectedClipID
                        ? EditorPalette.accentSoft
                        : Color.white.opacity(0.03)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    clip.id == model.selectedClipID
                        ? EditorPalette.accent.opacity(0.7)
                        : Color.clear
                )
        )
        .onTapGesture {
            model.selectClip(clip.id)
        }
    }

    var viewer: some View {
        ZStack {
            PlayerSurface(player: model.playback.player)
                .frame(height: 300)
            if model.previewMessage != nil {
                Text(model.previewMessage ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(12)
                    .background(
                        Color.black.opacity(0.6),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .padding(12)
    }
}
