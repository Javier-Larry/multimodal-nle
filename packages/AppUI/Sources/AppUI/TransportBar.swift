import SwiftUI

struct TransportBar: View {
    @ObservedObject var model: TimelineDemoModel

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.setEditTime(0)
            } label: {
                Image(systemName: "backward.end.fill")
            }
            .buttonStyle(.borderless)
            Button {
                model.setEditTime(max(model.editTime - 1, 0))
            } label: {
                Image(systemName: "backward.frame.fill")
            }
            .buttonStyle(.borderless)
            Button {
                model.togglePlayback()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12))
                    .frame(width: 22, height: 20)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut(.space, modifiers: [])
            Button {
                model.setEditTime(min(model.editTime + 1, model.maxEditTime))
            } label: {
                Image(systemName: "forward.frame.fill")
            }
            .buttonStyle(.borderless)

            Text(timecode(model.editTime))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .frame(width: 54, alignment: .leading)

            Slider(
                value: Binding(
                    get: { model.editTime },
                    set: { model.setEditTime($0) }
                ),
                in: 0...max(model.maxEditTime, 0.01)
            )
            .controlSize(.mini)
            .tint(EditorPalette.accent)

            Text(timecode(model.timelineDuration))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(EditorPalette.tertiaryText)
                .frame(width: 92, alignment: .trailing)

            AudioLevelMeterView(model: model)
        }
        .controlSize(.small)
    }

    private func timecode(_ seconds: Double) -> String {
        let fps = Double(model.project.frameRate.num) / Double(model.project.frameRate.den)
        return TimelineTimecode.string(seconds: seconds, frameRate: fps)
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
                    .fill(level > 0.85 ? Color.red : Color.green.opacity(0.85))
                    .frame(height: max(geometry.size.height * CGFloat(level), 1))
            }
        }
        .frame(width: 4, height: 16)
        .background(Color.white.opacity(0.08))
    }
}
