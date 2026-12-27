import SwiftUI

/// The hero mounting for the agent: a dark reactor well, one fixed and muted
/// brass calibration ring, and the cool-lit crystal itself. The ring is the only
/// stitched/machined moment around the agent and never animates.
struct AgentOrbAperture: View {
    let activity: AgentOrbActivity
    var orbSize: CGFloat = 152
    var accessibilityLabel: String? = "AI 助手"

    private var bezelSize: CGFloat {
        orbSize + 44
    }

    var body: some View {
        ZStack {
            well
            AgentOrbCalibrationRing(size: bezelSize)
            AgentOrbView(
                activity: activity,
                size: orbSize,
                accessibilityLabel: accessibilityLabel
            )
        }
        .frame(width: bezelSize, height: bezelSize)
        .accessibilityElement(children: .contain)
    }

    private var well: some View {
        Circle()
            .fill(
                LinearGradient(
                    colors: [
                        InstrumentColor.glass.color,
                        InstrumentColor.glassDeep.color
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                InstrumentColor.brass.color(opacity: 0.34),
                                InstrumentColor.brassLo.color(opacity: 0.22),
                                InstrumentColor.bezel.color
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.5
                    )
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.45),
                                InstrumentColor.bone.color(opacity: 0.06)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 3
                    )
                    .padding(5)
            }
            .shadow(color: Color.black.opacity(0.55), radius: 10, x: 0, y: 7)
            .frame(width: bezelSize, height: bezelSize)
    }
}

struct AgentOrbCalibrationRing: View {
    let size: CGFloat

    var body: some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let outer = min(canvasSize.width, canvasSize.height) / 2 - 12
            drawRadiusLines(center: center, radius: outer, in: context)
            drawTicks(center: center, radius: outer, in: context)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func drawRadiusLines(
        center: CGPoint,
        radius: CGFloat,
        in context: GraphicsContext
    ) {
        for (offset, alpha) in [(CGFloat(0), 0.5), (CGFloat(8), 0.26)] {
            let ringRect = CGRect(
                x: center.x - radius + offset,
                y: center.y - radius + offset,
                width: (radius - offset) * 2,
                height: (radius - offset) * 2
            )
            context.stroke(
                Path(ellipseIn: ringRect),
                with: .color(InstrumentColor.brassLo.color(opacity: alpha)),
                lineWidth: offset == 0 ? 1.2 : 0.8
            )
        }
    }

    private func drawTicks(
        center: CGPoint,
        radius: CGFloat,
        in context: GraphicsContext
    ) {
        let count = 72
        for index in 0..<count {
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi - .pi / 2
            let isMajor = index.isMultiple(of: 6)
            let length: CGFloat = isMajor ? 9 : 5
            let inner = radius - length
            var tick = Path()
            tick.move(
                to: CGPoint(
                    x: center.x + cos(angle) * inner,
                    y: center.y + sin(angle) * inner
                )
            )
            tick.addLine(
                to: CGPoint(
                    x: center.x + cos(angle) * (radius - 1.5),
                    y: center.y + sin(angle) * (radius - 1.5)
                )
            )
            context.stroke(
                tick,
                with: .color(
                    (isMajor ? InstrumentColor.brassHi : InstrumentColor.brass)
                        .color(opacity: isMajor ? 0.58 : 0.32)
                ),
                lineWidth: isMajor ? 1.25 : 0.75
            )
        }
    }
}
