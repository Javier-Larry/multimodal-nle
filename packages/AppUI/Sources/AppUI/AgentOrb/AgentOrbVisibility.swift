import AppKit
import SwiftUI

/// Pure gating rules shared by the probe and the orb view. Keeping the policy
/// outside AppKit lets tests cover pause, hidden-app and Reduce Motion cases.
struct AgentOrbVisibilityInput: Equatable {
    var appActive = false
    var appHidden = false
    var windowVisible = false
    var windowMiniaturized = false
    var windowOcclusionVisible = false
    var hasVisibleRect = false
}

enum AgentOrbRunGate {
    static func isInVisibleRegion(_ input: AgentOrbVisibilityInput) -> Bool {
        input.appActive
            && !input.appHidden
            && input.windowVisible
            && !input.windowMiniaturized
            && input.windowOcclusionVisible
            && input.hasVisibleRect
    }

    static func shouldRun(
        isInVisibleRegion: Bool,
        isControlActive: Bool,
        reduceMotion: Bool,
        renderMode: AgentOrbRenderMode
    ) -> Bool {
        isInVisibleRegion
            && isControlActive
            && !reduceMotion
            && renderMode == .live
    }
}

/// Bridges AppKit visibility facts (active app, visible window, clipped scroll
/// rect) into SwiftUI. The orb starts paused until this probe reports visible.
struct AgentOrbVisibilityProbe: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AgentOrbVisibilityView {
        let view = AgentOrbVisibilityView()
        view.onVisibilityChange = { [weak coordinator = context.coordinator] visible in
            coordinator?.receive(visible)
        }
        return view
    }

    func updateNSView(_ nsView: AgentOrbVisibilityView, context: Context) {
        context.coordinator.binding = $isVisible
        nsView.onVisibilityChange = { [weak coordinator = context.coordinator] visible in
            coordinator?.receive(visible)
        }
        nsView.scheduleRefresh()
    }

    @MainActor
    final class Coordinator {
        var binding: Binding<Bool>? {
            didSet { syncCurrentValue() }
        }
        private var lastValue: Bool?

        func receive(_ visible: Bool) {
            lastValue = visible
            guard let binding, binding.wrappedValue != visible else { return }
            binding.wrappedValue = visible
        }

        private func syncCurrentValue() {
            guard let binding, let lastValue, binding.wrappedValue != lastValue else {
                return
            }
            binding.wrappedValue = lastValue
        }
    }
}

@MainActor
final class AgentOrbVisibilityView: NSView {
    var onVisibilityChange: ((Bool) -> Void)?

    private var lastReported: Bool?
    private var refreshScheduled = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installObservers()
        scheduleRefresh()
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        installObservers()
        scheduleRefresh()
    }

    override func layout() {
        super.layout()
        scheduleRefresh()
    }

    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            self.refresh()
        }
    }

    func refresh() {
        let hasVisibleRect = bounds.width > 0
            && bounds.height > 0
            && !visibleRect.isEmpty
        let visible = AgentOrbRunGate.isInVisibleRegion(
            AgentOrbVisibilityInput(
                appActive: NSApp.isActive,
                appHidden: NSApp.isHidden,
                windowVisible: window?.isVisible == true,
                windowMiniaturized: window?.isMiniaturized == true,
                windowOcclusionVisible: window?.occlusionState.contains(.visible) == true,
                hasVisibleRect: hasVisibleRect
            )
        )
        publish(visible)
    }

    private func publish(_ visible: Bool) {
        guard visible != lastReported else { return }
        lastReported = visible
        onVisibilityChange?(visible)
    }

    private func installObservers() {
        let center = NotificationCenter.default
        center.removeObserver(self)
        let appNames: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification
        ]
        for name in appNames {
            center.addObserver(
                self,
                selector: #selector(handleEnvironmentChange),
                name: name,
                object: nil
            )
        }
        guard let window else { return }
        let windowNames: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.didResizeNotification,
            NSWindow.didChangeScreenNotification,
            NSWindow.willCloseNotification
        ]
        for name in windowNames {
            center.addObserver(
                self,
                selector: #selector(handleEnvironmentChange),
                name: name,
                object: window
            )
        }
        if let clipView = enclosingScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            center.addObserver(
                self,
                selector: #selector(handleEnvironmentChange),
                name: NSView.boundsDidChangeNotification,
                object: clipView
            )
        }
    }

    @objc private func handleEnvironmentChange() {
        scheduleRefresh()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}
