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
            Text(settings.kind.displayName)
                .font(.system(size: 9))
                .foregroundStyle(EditorPalette.tertiaryText)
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
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && model.assistantStage == nil && model.agentStage == nil
    }

}
