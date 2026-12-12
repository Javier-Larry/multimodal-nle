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
        }
        .controlSize(.small)
    }

    private func timecode(_ seconds: Double) -> String {
        let fps = Double(model.project.frameRate.num) / Double(model.project.frameRate.den)
        return TimelineTimecode.string(seconds: seconds, frameRate: fps)
    }
}
