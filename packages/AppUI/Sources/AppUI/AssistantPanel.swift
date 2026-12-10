import SwiftUI

/// Shell for the future L4 assistant. No fake replies: the send button stays
/// disabled until the Unix-socket sidecar is wired.
struct AssistantPanel: View {
    @ObservedObject var model: TimelineDemoModel
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(EditorPalette.stroke)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    bubble(
                        "AI 助手已就位。接入 L4 sidecar（Unix socket）后，这里会显示计划、diff 和逐条工具调用，应用前可预览。",
                        isUser: false
                    )
                    bubble(
                        "当前可用的确定性工具已有 23 个：剪辑、变速、关键帧、调色、LUT、抠像、遮罩等。",
                        isUser: false
                    )
                }
                .padding(12)
            }
            composer
        }
        .background(EditorPalette.panel)
    }

    private var header: some View {
        HStack {
            Image(systemName: "sparkles")
                .foregroundStyle(EditorPalette.accent)
            Text("AI 助手")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button {
                model.showsAssistant = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func bubble(_ text: String, isUser: Bool) -> some View {
        HStack {
            if isUser { Spacer() }
            Text(text)
                .font(.system(size: 11))
                .padding(9)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(
                            isUser
                                ? EditorPalette.accentSoft
                                : Color.white.opacity(0.05)
                        )
                )
            if !isUser { Spacer() }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $draft)
                .font(.system(size: 11))
                .scrollContentBackground(.hidden)
                .frame(height: 64)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.black.opacity(0.25))
                )
            HStack {
                Text("L4 未连接 · Unix socket")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.tertiaryText)
                Spacer()
                Button("发送") {}
                    .disabled(true)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(EditorPalette.panelRaised)
    }
}
