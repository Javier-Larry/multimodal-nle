import SwiftUI

/// Program monitor: the real player surface sits in a dark hide/steel bezel
/// with the transport rail attached underneath. Overlays stay on the screen
/// itself so their gesture coordinates match the video frame.
struct PreviewPane: View {
    @ObservedObject var model: TimelineDemoModel
    var showsTransformOverlay = true

    var body: some View {
        VStack(spacing: 8) {
            monitor
            TransportBar(model: model)
        }
        .padding(12)
    }

    private var monitor: some View {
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
                    PreviewHintPanel(message: message)
                }
            }
            .background(InstrumentColor.glassDeep.color)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        InstrumentColor.chromeLo.color(opacity: 0.34),
                        lineWidth: 1
                    )
            }
            .padding(7)
            .instrumentSurface(.chassis, cornerRadius: 12)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        InstrumentColor.bezel.color.opacity(0.9),
                        lineWidth: 1
                    )
            }
    }
}

/// Smoked panel over the monitor for the idle hint and playback errors.
private struct PreviewHintPanel: View {
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "film.stack")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(InstrumentColor.linen.color)
            Text(message)
                .font(InstrumentTypography.caption)
                .foregroundStyle(InstrumentColor.bone.color)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background {
            RoundedRectangle(cornerRadius: InstrumentMetric.radiusCard, style: .continuous)
                .fill(InstrumentColor.hideDeep.color.opacity(0.9))
        }
        .overlay {
            RoundedRectangle(cornerRadius: InstrumentMetric.radiusCard, style: .continuous)
                .strokeBorder(InstrumentColor.edgeLight.color(opacity: 0.4), lineWidth: 1)
        }
        .padding(12)
    }
}
