import SwiftUI

/// Bottom page strip. A recessed anodised rail sits in the hide chassis under
/// the shell's single stitched seam; the active page carries a mercury ring
/// and underline, and the AI page keeps the static Nucleus mark.
struct EditorPageSwitcher: View {
    @ObservedObject var model: TimelineDemoModel

    @State private var hoveredPage: EditorPage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            InstrumentStitchedLine(opacity: 0.42)
                .padding(.top, 1)
            HStack(spacing: 0) {
                Spacer(minLength: 12)
                rail
                Spacer(minLength: 12)
            }
            .padding(.vertical, 5)
        }
        .background {
            InstrumentSurfaceBackground(kind: .chassis, grain: true)
        }
    }

    private var rail: some View {
        HStack(spacing: 2) {
            ForEach(EditorPage.allCases) { page in
                pageTab(page)
            }
        }
        .padding(3)
        .background {
            InstrumentSurfaceBackground(
                kind: .recessed,
                cornerRadius: InstrumentMetric.radiusCard
            )
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: InstrumentMetric.radiusCard,
                style: .continuous
            )
            .strokeBorder(InstrumentColor.bone.color(opacity: 0.06), lineWidth: 1)
        }
    }

    // swiftlint:disable:next function_body_length
    private func pageTab(_ page: EditorPage) -> some View {
        let isActive = model.page == page
        let isHovered = hoveredPage == page
        return Button {
            model.page = page
        } label: {
            HStack(spacing: 6) {
                glyph(for: page, isActive: isActive, isHovered: isHovered)
                Text(page.title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(
                        isActive
                            ? InstrumentColor.bone.color
                            : (isHovered ? InstrumentColor.bone.color : InstrumentColor.linen.color)
                    )
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background {
                if isActive {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusControl,
                        style: .continuous
                    )
                    .fill(
                        LinearGradient(
                            colors: [
                                InstrumentColor.mercury.color(opacity: 0.26),
                                InstrumentColor.mercury.color(opacity: 0.08)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else if isHovered {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusControl,
                        style: .continuous
                    )
                    .fill(InstrumentColor.hideBase.color(opacity: 0.8))
                }
            }
            .overlay {
                if isActive {
                    RoundedRectangle(
                        cornerRadius: InstrumentMetric.radiusControl,
                        style: .continuous
                    )
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                InstrumentColor.mercury.color(opacity: 0.92),
                                InstrumentColor.mercury.color(opacity: 0.38)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
            }
            .overlay(alignment: .bottom) {
                if isActive {
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(InstrumentColor.mercury.color)
                        .frame(width: 18, height: 2)
                        .padding(.bottom, 2)
                }
            }
            .contentShape(
                RoundedRectangle(
                    cornerRadius: InstrumentMetric.radiusControl,
                    style: .continuous
                )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredPage = page
            } else if hoveredPage == page {
                hoveredPage = nil
            }
        }
        .animation(reduceMotion ? nil : InstrumentMotion.hover, value: isHovered)
        .animation(reduceMotion ? nil : InstrumentMotion.hover, value: isActive)
        .help(page.title)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    @ViewBuilder
    private func glyph(
        for page: EditorPage,
        isActive: Bool,
        isHovered: Bool
    ) -> some View {
        if page == .assistant {
            if isActive {
                AgentOrbMark(size: 15)
            } else {
                AgentOrbMark(
                    size: 15,
                    tint: isHovered ? InstrumentColor.bone.color : InstrumentColor.linen.color
                )
            }
        } else {
            Image(systemName: page.icon)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundStyle(
                    isActive
                        ? InstrumentColor.mercury.color
                        : (isHovered ? InstrumentColor.bone.color : InstrumentColor.linen.color)
                )
        }
    }
}
