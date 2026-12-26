import SwiftUI

// Chat chrome lives here so the page body stays focused on routing modes.
extension AssistantPage {
    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .foregroundStyle(EditorPalette.accent)
            Text("AI 剪辑对话")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Text("\(settings.kind.displayName) · \(settings.statusText)")
                .font(.system(size: 9))
                .foregroundStyle(
                    settings.isReady
                        ? EditorPalette.tertiaryText
                        : Color.orange
                )
            Button {
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorPalette.stroke).frame(height: 1)
        }
    }

    func messageRow(_ message: AssistantChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 60) }
            Text(message.text)
                .font(.system(size: 12))
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(
                            message.role == .user
                                ? EditorPalette.accentSoft
                                : Color.white.opacity(0.06)
                        )
                )
                .fixedSize(horizontal: false, vertical: true)
            if message.role == .assistant { Spacer(minLength: 60) }
        }
        .id(message.id)
    }

    var canSend: Bool {
        let hasText = !draft
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let ready = mode == .template || settings.isReady
        return hasText && ready
            && model.assistantStage == nil && model.agentStage == nil
    }

    var connectBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .foregroundStyle(EditorPalette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("先连接 DeepSeek")
                    .font(.system(size: 11, weight: .semibold))
                Text("这个预览版的 AI 功能需要联网和 DeepSeek API key。")
                    .font(.system(size: 9))
                    .foregroundStyle(EditorPalette.secondaryText)
            }
            Spacer()
            Button("验证并连接…") { showsSettings = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8).fill(EditorPalette.accentSoft)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

}
