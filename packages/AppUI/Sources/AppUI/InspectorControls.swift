import SwiftUI

/// Section header used by every inspector tab. Raised hide card with a machined
/// brass tick and hairline so long inspector stacks stay scannable.
struct InspectorSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 6) {
                InstrumentSectionTitle(title: title)
                Rectangle()
                    .fill(InstrumentColor.edgeLight.color(opacity: 0.24))
                    .frame(height: 1)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            InstrumentSurfaceBackground(
                kind: .raised,
                cornerRadius: InstrumentMetric.radiusCard
            )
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
        VStack(spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.linen.color)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(format(draft))
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.bone.color)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background {
                        RoundedRectangle(
                            cornerRadius: InstrumentMetric.radiusTag,
                            style: .continuous
                        )
                        .fill(InstrumentColor.recess.color(opacity: 0.78))
                        .overlay {
                            RoundedRectangle(
                                cornerRadius: InstrumentMetric.radiusTag,
                                style: .continuous
                            )
                            .strokeBorder(
                                InstrumentColor.edgeLight.color(opacity: 0.26),
                                lineWidth: 0.5
                            )
                        }
                    }
            }
            // Native control stays native; the silver tint lets its cap and
            // filled channel read as functional fader hardware.
            Slider(value: $draft, in: range) { editing in
                isEditing = editing
                if !editing {
                    onCommit(draft)
                }
            }
            .controlSize(.small)
            .tint(InstrumentColor.silver.color)
            .accessibilityLabel(title)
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
            .font(InstrumentTypography.caption)
            .foregroundStyle(InstrumentColor.smoke.color)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct InspectorChip: View {
    let title: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(InspectorChipStyle(isActive: isActive, isHovered: isHovered))
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : InstrumentMotion.hover, value: isHovered)
        .help(title)
    }
}

private struct InspectorChipStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFocused) private var isFocused
    let isActive: Bool
    let isHovered: Bool

    // swiftlint:disable:next function_body_length
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        configuration.label
            .foregroundStyle(foreground)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background {
                ZStack {
                    if isActive {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    InstrumentColor.mercury.color(
                                        opacity: isHovered ? 0.28 : 0.22
                                    ),
                                    InstrumentColor.mercury.color(opacity: 0.10)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else {
                        shape.fill(
                            InstrumentColor.hideDeep.color(
                                opacity: isHovered ? 0.9 : 0.66
                            )
                        )
                    }
                    if configuration.isPressed {
                        shape.fill(InstrumentColor.recess.color(opacity: 0.28))
                    }
                }
            }
            .overlay {
                if isActive {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                InstrumentColor.mercury.color(opacity: 0.9),
                                InstrumentColor.mercury.color(opacity: 0.42)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                } else {
                    shape.strokeBorder(
                        InstrumentColor.edgeLight.color(
                            opacity: isHovered ? 0.55 : 0.3
                        ),
                        lineWidth: 1
                    )
                }
            }
            .overlay {
                InstrumentFocusRing(isFocused: isFocused)
            }
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(
                reduceMotion ? nil : InstrumentMotion.hover,
                value: configuration.isPressed
            )
    }

    private var foreground: Color {
        if isActive { return InstrumentColor.bone.color }
        return isHovered ? InstrumentColor.bone.color : InstrumentColor.linen.color
    }
}

struct InspectorEmptyState: View {
    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusCard,
                    style: .continuous
                )
                .fill(InstrumentColor.recess.color(opacity: 0.78))
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusCard,
                    style: .continuous
                )
                .strokeBorder(InstrumentColor.edgeLight.color(opacity: 0.34), lineWidth: 1)
                Image(systemName: "rectangle.dashed")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(InstrumentColor.silver.color)
                    .accessibilityHidden(true)
            }
            .frame(width: 58, height: 58)
            VStack(spacing: 5) {
                Text("先在时间轴上选择一个片段")
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
                Text("变换、调色、抠像、关键帧和音频都会显示在这里。")
                    .font(InstrumentTypography.caption)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
