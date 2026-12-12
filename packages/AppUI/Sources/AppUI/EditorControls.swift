import SwiftUI

/// Icon + Chinese label. CapCut-style affordance: never an unexplained glyph
/// for a primary action.
struct EditorIconButton: View {
    let icon: String
    let title: String
    var shortcut: String?
    var isActive = false
    var tint: Color?
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .foregroundStyle(
                isEnabled
                    ? (isActive ? (tint ?? EditorPalette.accent) : Color.white.opacity(0.78))
                    : Color.white.opacity(0.28)
            )
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        isActive
                            ? (tint ?? EditorPalette.accent).opacity(0.16)
                            : Color.clear
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(shortcut.map { "\(title)（\($0)）" } ?? title)
    }
}

/// Compact tile used in the timeline tool strip and inspector tabs.
struct EditorToolTile: View {
    let icon: String
    let title: String
    var isActive = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .font(.system(size: 9, weight: .medium))
            }
            .frame(width: 46, height: 38)
            .foregroundStyle(
                isEnabled
                    ? (isActive ? EditorPalette.accent : Color.white.opacity(0.72))
                    : Color.white.opacity(0.25)
            )
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        isActive
                            ? EditorPalette.accentSoft
                            : Color.white.opacity(0.035)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        isActive
                            ? EditorPalette.accent.opacity(0.55)
                            : Color.clear
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(title)
    }
}

struct EditorProminentButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(EditorPalette.export)
            )
        }
        .buttonStyle(.plain)
    }
}
