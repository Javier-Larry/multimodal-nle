import SwiftUI

struct InstrumentLamp: View {
    let color: InstrumentRGB
    var isOn = true
    var size: CGFloat = 6

    var body: some View {
        Circle()
            .fill(isOn ? color.color : InstrumentColor.brassDeep.color)
            .frame(width: size, height: size)
            .overlay {
                Circle()
                    .strokeBorder(
                        isOn
                            ? color.color(opacity: 0.35)
                            : InstrumentColor.edgeLight.color(opacity: 0.35),
                        lineWidth: 1
                    )
                    .padding(-2)
            }
            .shadow(
                color: isOn ? color.color(opacity: 0.55) : .clear,
                radius: 3
            )
            .accessibilityHidden(true)
    }
}

/// Compact status plate. The wording, not the colour alone, carries meaning.
struct InstrumentTag: View {
    let title: String
    var tint: InstrumentRGB = InstrumentColor.linen
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
            }
            Text(title)
                .font(InstrumentTypography.micro)
                .lineLimit(1)
        }
        .foregroundStyle(tint.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            InstrumentSurfaceBackground(
                kind: .raised,
                cornerRadius: InstrumentMetric.radiusTag
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusTag,
                style: .continuous
            )
            .strokeBorder(tint.color(opacity: 0.2), lineWidth: 1)
        }
    }
}

struct InstrumentSectionTitle: View {
    let title: String
    var detail: String?
    var eyebrow: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow {
                    Text(eyebrow)
                        .font(InstrumentTypography.mono(9, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(InstrumentColor.phosphor.color(opacity: 0.78))
                }
                Text(title)
                    .font(InstrumentTypography.section)
                    .foregroundStyle(InstrumentColor.bone.color)
            }
            if let detail {
                Text(detail)
                    .font(InstrumentTypography.readoutSmall)
                    .foregroundStyle(InstrumentColor.smoke.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Mercury focus ring shared by the custom instrument button styles. It is
/// drawn outside the control footprint so keyboard focus never shifts layout.
struct InstrumentFocusRing: View {
    var isFocused: Bool
    var cornerRadius = InstrumentMetric.radiusControl

    var body: some View {
        if isFocused {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(InstrumentColor.mercury.color, lineWidth: 2)
                .padding(-2.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

struct InstrumentPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        configuration.label
            .font(InstrumentTypography.button)
            .foregroundStyle(InstrumentColor.cadmiumInk.color)
            .padding(.horizontal, compact ? 9 : 13)
            .padding(.vertical, compact ? 6 : 7)
            .background {
                ZStack {
                    shape.fill(InstrumentColor.cadmium.color)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.18),
                                Color.clear,
                                Color.black.opacity(0.16)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.strokeBorder(
                        InstrumentMetal.brassEdge,
                        lineWidth: 1
                    )
                }
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(Color.white.opacity(0.2))
                    .frame(height: 1)
                    .padding(.horizontal, compact ? 6 : 9)
                    .padding(.top, 1.5)
            }
            .clipShape(shape)
            .overlay {
                InstrumentFocusRing(isFocused: isFocused)
            }
            .shadow(color: Color.black.opacity(0.35), radius: 1.5, x: 0, y: 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(InstrumentMotion.hover, value: configuration.isPressed)
    }
}

struct InstrumentSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(InstrumentColor.bone.color)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background {
                ZStack {
                    InstrumentSurfaceBackground(
                        kind: .raised,
                        cornerRadius: InstrumentMetric.radiusControl
                    )
                    if configuration.isPressed {
                        shape.fill(Color.black.opacity(0.16))
                    }
                }
            }
            .overlay {
                InstrumentFocusRing(isFocused: isFocused)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(InstrumentMotion.hover, value: configuration.isPressed)
    }
}

struct InstrumentQuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(InstrumentColor.linen.color)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusControl,
                    style: .continuous
                )
                .fill(
                    configuration.isPressed
                        ? InstrumentColor.hideRaised.color(opacity: 0.8)
                        : Color.clear
                )
            )
            .overlay {
                InstrumentFocusRing(isFocused: isFocused)
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.36)
            .animation(InstrumentMotion.hover, value: configuration.isPressed)
    }
}

extension View {
    /// One glyph + one Chinese label remains the affordance rule for toolbars.
    func instrumentEmphasizedText() -> some View {
        font(InstrumentTypography.title)
            .foregroundStyle(InstrumentColor.bone.color)
    }
}
