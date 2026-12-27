import SwiftUI

/// Icon + Chinese label. CapCut-style affordance: never an unexplained glyph
/// for a primary action. The agent entry swaps the glyph for the static Nucleus
/// mark while keeping the same hit target, label and shortcut behaviour.
struct EditorIconButton: View {
    let icon: String
    let title: String
    var shortcut: String?
    var isActive = false
    var tint: Color?
    var isEnabled = true
    var usesAgentMark = false
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if usesAgentMark {
                    if isActive {
                        AgentOrbMark(size: 15)
                    } else {
                        AgentOrbMark(
                            size: 15,
                            tint: isEnabled
                                ? InstrumentColor.linen.color
                                : InstrumentColor.smoke.color.opacity(0.5)
                        )
                    }
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(
            EditorKeyButtonStyle(
                isActive: isActive,
                tint: tint,
                isHovered: isHovered
            )
        )
        .disabled(!isEnabled)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : InstrumentMotion.hover, value: isHovered)
        .help(shortcut.map { "\(title)（\($0)）" } ?? title)
    }
}

/// Machined keycap: quiet raised hide at rest, mercury anodised ring when
/// active. Kept private so the shared control API stays a plain Button.
private struct EditorKeyButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFocused) private var isFocused
    let isActive: Bool
    let tint: Color?
    let isHovered: Bool

    // swiftlint:disable:next function_body_length
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: InstrumentMetric.radiusControl,
            style: .continuous
        )
        let accent = tint ?? EditorPalette.accent
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(foreground(accent: accent))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background {
                ZStack {
                    if isActive {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    accent.opacity(isHovered ? 0.30 : 0.22),
                                    accent.opacity(0.08)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else if isHovered && isEnabled {
                        shape.fill(InstrumentColor.hideRaised.color.opacity(0.9))
                    } else if isEnabled {
                        shape.fill(InstrumentColor.hideBase.color(opacity: 0.42))
                    }
                    if configuration.isPressed && isEnabled {
                        shape.fill(InstrumentColor.recess.color(opacity: 0.3))
                    }
                }
            }
            .overlay {
                if isActive {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                accent.opacity(0.9),
                                accent.opacity(0.42)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                } else {
                    shape.strokeBorder(
                        InstrumentColor.edgeLight.color(
                            opacity: isHovered && isEnabled ? 0.48 : 0.24
                        ),
                        lineWidth: 1
                    )
                }
            }
            .overlay {
                InstrumentFocusRing(isFocused: isFocused)
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1) : 0.38)
            .scaleEffect(
                configuration.isPressed && isEnabled && !reduceMotion ? 0.985 : 1
            )
            .animation(
                reduceMotion ? nil : InstrumentMotion.hover,
                value: configuration.isPressed
            )
    }

    private func foreground(accent: Color) -> Color {
        guard isEnabled else { return InstrumentColor.smoke.color.opacity(0.6) }
        if isActive { return accent }
        return isHovered ? InstrumentColor.bone.color : InstrumentColor.linen.color
    }
}

/// Compact tile used in the timeline tool strip and inspector tabs.
struct EditorToolTile: View {
    let icon: String
    let title: String
    var isActive = false
    var isEnabled = true
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(EditorToolTileStyle(isActive: isActive, isHovered: isHovered))
        .disabled(!isEnabled)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : InstrumentMotion.hover, value: isHovered)
        .help(title)
    }
}

private struct EditorToolTileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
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
            .frame(width: 46, height: 38)
            .foregroundStyle(foreground)
            .background {
                ZStack {
                    if isActive {
                        InstrumentSurfaceBackground(
                            kind: .recessed,
                            cornerRadius: InstrumentMetric.radiusControl
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    InstrumentColor.mercury.color(
                                        opacity: isHovered ? 0.24 : 0.18
                                    ),
                                    InstrumentColor.mercury.color(opacity: 0.05)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    } else {
                        shape.fill(
                            InstrumentColor.hideBase.color(
                                opacity: isHovered && isEnabled ? 0.92 : 0.56
                            )
                        )
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    InstrumentColor.bone.color(opacity: 0.035),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                    if configuration.isPressed && isEnabled {
                        shape.fill(InstrumentColor.recess.color(opacity: 0.26))
                    }
                }
            }
            .overlay {
                if isActive {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                InstrumentColor.mercury.color(opacity: 0.82),
                                InstrumentColor.mercury.color(opacity: 0.34)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                } else {
                    shape.strokeBorder(
                        InstrumentColor.edgeLight.color(
                            opacity: isHovered && isEnabled ? 0.46 : 0.24
                        ),
                        lineWidth: 1
                    )
                }
            }
            .overlay {
                InstrumentFocusRing(isFocused: isFocused)
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.36)
            .animation(
                reduceMotion ? nil : InstrumentMotion.hover,
                value: configuration.isPressed
            )
    }

    private var foreground: Color {
        guard isEnabled else { return InstrumentColor.smoke.color.opacity(0.55) }
        if isActive { return InstrumentColor.mercury.color }
        return isHovered ? InstrumentColor.bone.color : InstrumentColor.linen.color
    }
}

/// Cadmium is reserved for the one emphasised action in a strip. The shared
/// instrument primary style supplies the ink, edge and pressed feedback.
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
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .buttonStyle(InstrumentPrimaryButtonStyle(compact: true))
        .help(title)
    }
}
