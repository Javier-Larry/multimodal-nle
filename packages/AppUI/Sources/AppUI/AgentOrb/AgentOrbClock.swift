import Foundation

struct AgentOrbPhase: Equatable, Sendable {
    var yaw: Float
    var breathPhase: Float
    var orbitPhase: Float
    var glow: Float
    var yawSpeed: Float
    var breathSpeed: Float
    var orbitSpeed: Float

    static let resting = AgentOrbPhase(
        yaw: 0.55,
        breathPhase: 2.15,
        orbitPhase: 0.85,
        glow: 0.55,
        yawSpeed: 0,
        breathSpeed: 0,
        orbitSpeed: 0
    )

    static func still(activity: AgentOrbActivity) -> AgentOrbPhase {
        var phase = resting
        phase.glow = activity.profile.glow
        return phase
    }
}

/// Integrates rotation, breath and orbit phases with an eased speed change so
/// moving between idle and streaming never restarts the crystal with a jump.
struct AgentOrbClock: Equatable, Sendable {
    private(set) var phase = AgentOrbPhase.resting
    private var lastDate: Date?
    private var hasPrimed = false

    mutating func reset(at date: Date? = nil) {
        lastDate = date
    }

    @discardableResult
    mutating func advance(
        to date: Date,
        activity: AgentOrbActivity
    ) -> AgentOrbPhase {
        let profile = activity.profile
        guard let previous = lastDate else {
            lastDate = date
            primeIfNeeded(with: profile)
            return phase
        }
        let delta = min(max(Float(date.timeIntervalSince(previous)), 0), 0.05)
        lastDate = date
        guard delta > 0 else { return phase }

        blendSpeeds(toward: profile, delta: delta)
        phase.yaw += 2 * .pi * phase.yawSpeed * delta
        phase.breathPhase += 2 * .pi * phase.breathSpeed * delta
        phase.orbitPhase += 2 * .pi * phase.orbitSpeed * delta
        return phase
    }

    private mutating func primeIfNeeded(with profile: AgentOrbProfile) {
        guard !hasPrimed else { return }
        hasPrimed = true
        phase.yawSpeed = profile.revolutionsPerSecond
        phase.breathSpeed = profile.breathHz
        phase.orbitSpeed = profile.orbitHz
        phase.glow = profile.glow
    }

    private mutating func blendSpeeds(
        toward profile: AgentOrbProfile,
        delta: Float
    ) {
        let smoothing = 1 - exp(-delta / 0.25)
        phase.yawSpeed += (profile.revolutionsPerSecond - phase.yawSpeed) * smoothing
        phase.breathSpeed += (profile.breathHz - phase.breathSpeed) * smoothing
        phase.orbitSpeed += (profile.orbitHz - phase.orbitSpeed) * smoothing
        phase.glow += (profile.glow - phase.glow) * smoothing
    }
}

/// Lightweight mutable clock holder for Canvas. It does not publish SwiftUI
/// state; drawing is already scheduled by `TimelineView`.
final class AgentOrbDriver {
    private var clock = AgentOrbClock()

    func reset() {
        clock.reset()
    }

    func frame(
        at date: Date,
        activity: AgentOrbActivity,
        size: CGSize
    ) -> AgentOrbFrame {
        let phase = clock.advance(to: date, activity: activity)
        return AgentOrbProjector.frame(
            phase: phase,
            activity: activity,
            size: size,
            mesh: .icosahedron
        )
    }
}
