import SwiftUI

/// Section header used by every inspector tab.
struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(EditorPalette.secondaryText)
                .textCase(.uppercase)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(EditorPalette.panelRaised)
        )
    }
}

/// A slider that edits a local draft and commits once, on mouse-up.
///
/// Committing every tick would push one undo entry per pixel of travel. The
/// draft also lets the preview update after release without fighting the model.
struct InspectorSlider: View {
    let title: String
    let range: ClosedRange<Double>
    let value: Double
    let format: (Double) -> String
    let onCommit: (Double) -> Void

    @State private var draft: Double
    @State private var isEditing = false

    init(
        _ title: String,
        range: ClosedRange<Double>,
        value: Double,
        format: @escaping (Double) -> String = { String(format: "%.2f", $0) },
        onCommit: @escaping (Double) -> Void
    ) {
        self.title = title
        self.range = range
        self.value = value
        self.format = format
        self.onCommit = onCommit
        _draft = State(initialValue: value)
    }

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(EditorPalette.secondaryText)
                Spacer()
                Text(format(draft))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
            }
            Slider(value: $draft, in: range) { editing in
                isEditing = editing
                if !editing {
                    onCommit(draft)
                }
            }
            .controlSize(.small)
            .tint(EditorPalette.accent)
        }
        .onChange(of: value) { _, newValue in
            if !isEditing {
                draft = newValue
            }
        }
    }
}

struct InspectorHint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10))
            .foregroundStyle(EditorPalette.tertiaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct InspectorChip: View {
    let title: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(
                        isActive ? EditorPalette.accentSoft : Color.white.opacity(0.06)
                    )
                )
                .overlay(
                    Capsule().stroke(
                        isActive ? EditorPalette.accent.opacity(0.7) : EditorPalette.stroke
                    )
                )
                .foregroundStyle(isActive ? EditorPalette.accent : Color.white.opacity(0.72))
        }
        .buttonStyle(.plain)
    }
}

struct InspectorEmptyState: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.dashed")
                .font(.system(size: 26))
            Text("先在时间轴上选择一个片段")
                .font(.system(size: 12))
            Text("变换、调色、抠像、关键帧和音频都会显示在这里。")
                .font(.system(size: 10))
                .multilineTextAlignment(.center)
                .foregroundStyle(EditorPalette.tertiaryText)
        }
        .foregroundStyle(EditorPalette.secondaryText)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
