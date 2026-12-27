import SwiftUI

/// Playback transport on a recessed hide rail. The play toggle carries the
/// cadmium action finish; every key keeps its original command and the space
/// shortcut stays on the play toggle.
struct TransportBar: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                transportKey(systemName: "backward.end.fill", help: "回到开头") {
                    model.setEditTime(0)
                }
                transportKey(systemName: "backward.frame.fill", help: "后退 1 秒") {
                    model.setEditTime(max(model.editTime - 1, 0))
                }
                Button {
                    model.togglePlayback()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 14)
                }
                .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
                .keyboardShortcut(.space, modifiers: [])
                .help(model.isPlaying ? "暂停（空格）" : "播放（空格）")
                .accessibilityLabel(model.isPlaying ? "暂停" : "播放")
                transportKey(systemName: "forward.frame.fill", help: "前进 1 秒") {
                    model.setEditTime(min(model.editTime + 1, model.maxEditTime))
                }
            }

            Text(timecode(model.editTime))
                .font(InstrumentTypography.readout)
                .foregroundStyle(InstrumentColor.bone.color)
                .lineLimit(1)
                .frame(width: 78, alignment: .leading)

            Slider(
                value: Binding(
                    get: { model.editTime },
                    set: { model.setEditTime($0) }
                ),
                in: 0...max(model.maxEditTime, 0.01)
            )
            .controlSize(.mini)
            .tint(InstrumentColor.mercury.color)

            Text(timecode(model.timelineDuration))
                .font(InstrumentTypography.readoutSmall)
                .foregroundStyle(InstrumentColor.smoke.color)
                .lineLimit(1)
                .frame(width: 92, alignment: .trailing)

            AudioLevelMeterView(model: model)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .instrumentSurface(.recessed, cornerRadius: InstrumentMetric.radiusCard)
        .controlSize(.small)
    }

    private func transportKey(
        systemName: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
        }
        .buttonStyle(TransportKeyButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    private func timecode(_ seconds: Double) -> String {
        let fps = Double(model.project.frameRate.num) / Double(model.project.frameRate.den)
        return TimelineTimecode.string(seconds: seconds, frameRate: fps)
    }
}

/// Small raised keycap for transport jumps; pressed state compresses like the
/// shared instrument button styles rather than adding continuous animation.
private struct TransportKeyButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        configuration.label
            .foregroundStyle(
                isEnabled
                    ? InstrumentColor.linen.color
                    : InstrumentColor.smoke.color.opacity(0.45)
            )
            .frame(width: 24, height: 24)
            .background {
                ZStack {
                    InstrumentSurfaceBackground(kind: .raised, cornerRadius: 5)
                    if configuration.isPressed {
                        shape.fill(InstrumentColor.recess.color.opacity(0.6))
                    }
                }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(InstrumentMotion.hover, value: configuration.isPressed)
    }
}

private struct AudioLevelMeterView: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
            let levels = model.playback.audioLevels
            HStack(alignment: .bottom, spacing: 2) {
                bar(level: levels.displayLeft)
                bar(level: levels.displayRight)
            }
            .frame(width: 12, height: 16, alignment: .bottom)
            .help("实时音频峰值")
        }
    }

    private func bar(level: Float) -> some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 1)
                    .fill(
                        level > 0.85
                            ? InstrumentColor.danger.color
                            : InstrumentColor.phosphor.color.opacity(0.86)
                    )
                    .frame(height: max(geometry.size.height * CGFloat(level), 1))
            }
        }
        .frame(width: 4, height: 16)
        .background(
            RoundedRectangle(cornerRadius: 1)
                .fill(InstrumentColor.recess.color)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 1)
                .strokeBorder(InstrumentColor.edgeLight.color(opacity: 0.3), lineWidth: 1)
        )
    }
}
