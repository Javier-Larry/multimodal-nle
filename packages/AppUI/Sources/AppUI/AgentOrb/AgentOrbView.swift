import SwiftUI

enum AgentOrbRenderMode: Equatable {
    case live
    case still
}

private struct AgentOrbRenderModeKey: EnvironmentKey {
    static let defaultValue = AgentOrbRenderMode.live
}

extension EnvironmentValues {
    /// Offscreen renderers and tests ask for the composed still frame. Normal
    /// app surfaces keep the live mode and still honour Reduce Motion.
    var agentOrbRenderMode: AgentOrbRenderMode {
        get { self[AgentOrbRenderModeKey.self] }
        set { self[AgentOrbRenderModeKey.self] = newValue }
    }
}

/// The live agent presence. It renders one lightweight Canvas, pauses whenever
/// it is hidden or inactive, and freezes to a composed still under Reduce Motion.
struct AgentOrbView: View {
    let activity: AgentOrbActivity
    var size: CGFloat = 24
    var accessibilityLabel: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.agentOrbRenderMode) private var renderMode
    @State private var isInVisibleRegion = false
    @State private var driver = AgentOrbDriver()

    private var square: CGSize {
        CGSize(width: max(size, 0), height: max(size, 0))
    }

    private var isRunning: Bool {
        AgentOrbRunGate.shouldRun(
            isInVisibleRegion: isInVisibleRegion,
            isControlActive: controlActiveState != .inactive,
            reduceMotion: reduceMotion,
            renderMode: renderMode
        )
    }

    private var interval: TimeInterval {
        activity.profile.usesHighFrameRate ? 1.0 / 60.0 : 1.0 / 30.0
    }

    var body: some View {
        Group {
            if let accessibilityLabel {
                orb
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(accessibilityLabel))
            } else {
                orb.accessibilityHidden(true)
            }
        }
    }

    private var orb: some View {
        ZStack {
            if reduceMotion || renderMode == .still || size <= 0 {
                AgentOrbCanvasView(
                    frame: AgentOrbProjector.frame(
                        phase: .still(activity: activity),
                        activity: activity,
                        size: square
                    ),
                    reduceTransparency: reduceTransparency
                )
            } else {
                TimelineView(
                    .animation(minimumInterval: interval, paused: !isRunning)
                ) { timeline in
                    AgentOrbCanvasView(
                        frame: driver.frame(
                            at: timeline.date,
                            activity: activity,
                            size: square
                        ),
                        reduceTransparency: reduceTransparency
                    )
                }
            }
        }
        .frame(width: square.width, height: square.height)
        .background {
            if renderMode == .live && !reduceMotion && size > 0 {
                AgentOrbVisibilityProbe(isVisible: $isInVisibleRegion)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: isRunning) { _, running in
            if running {
                driver.reset()
            }
        }
    }
}

/// Static Nucleus mark for navigation, toolbars and the project browser. A
/// tinted mark behaves like any other line icon; passing no tint renders the
/// full cool crystal as a small brand jewel.
struct AgentOrbMark: View {
    var size: CGFloat = 16
    var tint: Color?

    var body: some View {
        if let tint {
            Canvas { context, _ in
                let frame = AgentOrbProjector.frame(
                    phase: .still(activity: .idle),
                    activity: .idle,
                    size: CGSize(width: size, height: size)
                )
                AgentOrbPainter.drawMark(frame: frame, tint: tint, in: context)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        } else {
            AgentOrbCanvasView(
                frame: AgentOrbProjector.frame(
                    phase: .still(activity: .idle),
                    activity: .idle,
                    size: CGSize(width: size, height: size)
                ),
                reduceTransparency: true
            )
            .frame(width: size, height: size)
        }
    }
}
