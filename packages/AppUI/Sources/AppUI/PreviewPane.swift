import SwiftUI

struct PreviewPane: View {
    @ObservedObject var model: TimelineDemoModel
    var showsTransformOverlay = true

    var body: some View {
        VStack(spacing: 6) {
            PlayerSurface(player: model.playback.player)
                .frame(height: 260)
                .overlay {
                    if showsTransformOverlay,
                       let clip = model.selectedClip,
                       clip.sourceKind != .sequence {
                        PreviewTransformOverlay(model: model, clip: clip)
                    }
                }
                .overlay {
                    if let message = model.previewMessage {
                        VStack(spacing: 8) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 22))
                            Text(message)
                                .font(.system(size: 11))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(14)
                        .background(
                            Color.black.opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                }
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(EditorPalette.stroke)
                )
            TransportBar(model: model)
        }
        .padding(12)
    }

}
