import CoreGraphics
import Foundation
import Testing
import simd
@testable import AppUI

@Suite("Agent orb geometry and clock")
struct AgentOrbTests {
    @Test("the icosahedron has twelve vertices, thirty edges and twenty outward faces")
    func meshTopology() throws {
        let mesh = AgentOrbMesh.icosahedron
        #expect(mesh.vertices.count == 12)
        #expect(mesh.edges.count == 30)
        #expect(mesh.faces.count == 20)
        #expect(mesh.orbits.count == 3)
        for vertex in mesh.vertices {
            #expect(abs(simd_length(vertex) - 1) < 0.0001)
        }
        var uniqueEdges = Set<String>()
        for face in mesh.faces {
            #expect(simd_dot(face.normal, face.centroid) > 0)
            #expect(abs(simd_length(face.normal) - 1) < 0.0001)
            uniqueEdges.insert("\(min(face.first, face.second))-\(max(face.first, face.second))")
            uniqueEdges.insert("\(min(face.second, face.third))-\(max(face.second, face.third))")
            uniqueEdges.insert("\(min(face.third, face.first))-\(max(face.third, face.first))")
        }
        #expect(uniqueEdges.count == 30)
        for edge in mesh.edges {
            #expect(edge.firstFace != edge.secondFace)
            #expect(mesh.faces.indices.contains(edge.firstFace))
            #expect(mesh.faces.indices.contains(edge.secondFace))
        }
    }

    @Test("static projection is finite, depth sorted and fits the canvas")
    func staticProjection() throws {
        let frame = AgentOrbProjector.frame(
            phase: .still(activity: .idle),
            activity: .idle,
            size: CGSize(width: 152, height: 152)
        )
        #expect(frame.showOrbits)
        #expect(frame.highDetail)
        #expect((8...14).contains(frame.faces.count))
        #expect((12...24).contains(frame.edges.count))
        #expect(frame.edges.count + frame.backEdges.count == 30)
        #expect(frame.backEdges.allSatisfy { $0.alpha <= 0.16 + 0.0001 })
        #expect(frame.vertices.count == 12)
        #expect(frame.vertices.filter { $0.alpha > 0.5 }.count >= 6)
        // The lattice is hollow: strokes only, never filled faces.
        #expect(frame.activity.paintPlan == .hollowWireframe)
        #expect(!frame.activity.paintPlan.fillsFaces)
        #expect(frame.activity.paintPlan.strokesEdges)
        #expect(frame.activity.paintPlan.drawsVertexPoints)
        #expect(frame.activity.palette == .monochrome)
        #expect(!frame.frontOrbits.isEmpty)
        #expect(!frame.backOrbits.isEmpty)
        #expect(!frame.frontNodes.isEmpty || !frame.backNodes.isEmpty)
        for (index, face) in frame.faces.enumerated() {
            if index > 0 {
                #expect(face.depth <= frame.faces[index - 1].depth)
            }
            #expect((0...1).contains(face.shade))
            for point in face.points {
                #expect(point.x.isFinite && point.y.isFinite)
                #expect(point.x >= -1 && point.x <= 153)
                #expect(point.y >= -1 && point.y <= 153)
            }
        }
        for edge in frame.edges {
            #expect(edge.alpha >= 0 && edge.alpha <= 1)
            #expect(edge.start.x.isFinite && edge.start.y.isFinite)
        }
        for path in frame.frontOrbits + frame.backOrbits {
            #expect(!path.points.isEmpty)
            let inside = path.points.allSatisfy { point in
                point.x >= -1 && point.x <= 153 && point.y >= -1 && point.y <= 153
            }
            #expect(inside)
        }
    }

    @Test("compact orbs drop orbit detail, stay deterministic and use a larger core")
    func compactProjection() throws {
        let first = AgentOrbProjector.frame(
            phase: .still(activity: .working),
            activity: .working,
            size: CGSize(width: 24, height: 24)
        )
        let second = AgentOrbProjector.frame(
            phase: .still(activity: .working),
            activity: .working,
            size: CGSize(width: 24, height: 24)
        )
        #expect(first == second)
        #expect(!first.showOrbits)
        #expect(first.backOrbits.isEmpty)
        #expect(first.frontNodes.isEmpty)
        #expect(first.coreRadius > 8)
    }

    @Test("orbits and facets stay inside the canvas across a full rotation")
    func rotationBounds() {
        let size = CGSize(width: 152, height: 152)
        for step in 0..<16 {
            var phase = AgentOrbPhase.still(activity: .idle)
            phase.yaw = Float(step) / 16 * 2 * .pi
            let frame = AgentOrbProjector.frame(
                phase: phase,
                activity: .idle,
                size: size
            )
            let pathPoints = (frame.frontOrbits + frame.backOrbits)
                .flatMap(\.points)
            let facePoints = frame.faces.flatMap(\.points)
            let allPoints = pathPoints + facePoints
            let inside = allPoints.allSatisfy { point in
                point.x >= -1 && point.x <= size.width + 1
                    && point.y >= -1 && point.y <= size.height + 1
            }
            #expect(inside, "projection escaped the canvas at step \(step)")
        }
    }

    @Test("the clock caps long gaps and eases activity changes")
    func clock() {
        var clock = AgentOrbClock()
        let start = Date(timeIntervalSinceReferenceDate: 100)
        let idle = clock.advance(to: start, activity: .idle)
        #expect(idle.yaw == AgentOrbPhase.resting.yaw)

        let afterGap = clock.advance(
            to: start.addingTimeInterval(1.0),
            activity: .idle
        )
        let maximumStep = Float(2 * Double.pi * 0.05 * 0.06) + 0.0001
        #expect(afterGap.yaw - idle.yaw > 0)
        #expect(afterGap.yaw - idle.yaw <= maximumStep)

        let afterBlend = clock.advance(
            to: start.addingTimeInterval(1.0 + 1.0 / 60.0),
            activity: .streaming
        )
        #expect(afterBlend.yawSpeed > AgentOrbMotion.idleRevolutionsPerSecond)
        #expect(afterBlend.yawSpeed < AgentOrbMotion.streamingRevolutionsPerSecond)

        let sameMoment = clock.advance(
            to: start.addingTimeInterval(1.0 + 1.0 / 60.0),
            activity: .streaming
        )
        #expect(sameMoment == afterBlend)
    }

    @Test("rebuilding the driver after a pause resumes without a time jump")
    func pauseResume() {
        var clock = AgentOrbClock()
        let start = Date(timeIntervalSinceReferenceDate: 500)
        _ = clock.advance(to: start, activity: .streaming)
        let paused = clock.advance(
            to: start.addingTimeInterval(0.016),
            activity: .streaming
        )
        clock.reset()
        let resumedAt = start.addingTimeInterval(30)
        let resumed = clock.advance(to: resumedAt, activity: .streaming)
        #expect(resumed.yaw == paused.yaw)
        #expect(resumed.breathPhase == paused.breathPhase)
        #expect(resumed.orbitPhase == paused.orbitPhase)
    }

    @Test("the run gate pauses for hidden apps, miniaturized windows and Reduce Motion")
    // swiftlint:disable:next function_body_length
    func runGate() {
        let visibleInput = AgentOrbVisibilityInput(
            appActive: true,
            appHidden: false,
            windowVisible: true,
            windowMiniaturized: false,
            windowOcclusionVisible: true,
            hasVisibleRect: true
        )
        #expect(AgentOrbRunGate.isInVisibleRegion(visibleInput))
        var blocked = visibleInput
        blocked.appActive = false
        #expect(!AgentOrbRunGate.isInVisibleRegion(blocked))
        blocked = visibleInput
        blocked.appHidden = true
        #expect(!AgentOrbRunGate.isInVisibleRegion(blocked))
        blocked = visibleInput
        blocked.windowVisible = false
        #expect(!AgentOrbRunGate.isInVisibleRegion(blocked))
        blocked = visibleInput
        blocked.windowMiniaturized = true
        #expect(!AgentOrbRunGate.isInVisibleRegion(blocked))
        blocked = visibleInput
        blocked.windowOcclusionVisible = false
        #expect(!AgentOrbRunGate.isInVisibleRegion(blocked))
        blocked = visibleInput
        blocked.hasVisibleRect = false
        #expect(!AgentOrbRunGate.isInVisibleRegion(blocked))
        #expect(AgentOrbRunGate.shouldRun(
            isInVisibleRegion: true,
            isControlActive: true,
            reduceMotion: false,
            renderMode: .live
        ))
        #expect(!AgentOrbRunGate.shouldRun(
            isInVisibleRegion: true,
            isControlActive: false,
            reduceMotion: false,
            renderMode: .live
        ))
        #expect(!AgentOrbRunGate.shouldRun(
            isInVisibleRegion: true,
            isControlActive: true,
            reduceMotion: true,
            renderMode: .live
        ))
        #expect(!AgentOrbRunGate.shouldRun(
            isInVisibleRegion: true,
            isControlActive: true,
            reduceMotion: false,
            renderMode: .still
        ))
    }
}

@Suite("Agent orb motion and colour")
struct AgentOrbMotionTests {
    @Test("idle breathes gently; working and streaming spin much faster")
    func motionProfiles() {
        let idle = AgentOrbActivity.idle.profile
        let working = AgentOrbActivity.working.profile
        let streaming = AgentOrbActivity.streaming.profile
        let asking = AgentOrbActivity.asking.profile
        let attention = AgentOrbActivity.attention.profile

        #expect(idle.revolutionsPerSecond > 0.02 && idle.revolutionsPerSecond <= 0.08)
        #expect(idle.breathHz > 0 && idle.breathHz <= 0.25)
        #expect(idle.breathAmplitude >= 0.03 && idle.breathAmplitude <= 0.08)
        // Working/streaming must read as "spinning fast", not a nudge.
        #expect(working.revolutionsPerSecond >= idle.revolutionsPerSecond * 5)
        #expect(streaming.revolutionsPerSecond > working.revolutionsPerSecond)
        #expect(working.usesHighFrameRate)
        #expect(streaming.usesHighFrameRate)
        #expect(idle.usesHighFrameRate == false)
        #expect(asking.usesHighFrameRate == false)
        #expect(asking.revolutionsPerSecond < working.revolutionsPerSecond)
        #expect(attention.usesHighFrameRate == false)
    }

    @Test("the clock turns the wireframe far faster while working than while idle")
    func workingSpinIsFasterThanIdle() {
        func yawAdvance(activity: AgentOrbActivity) -> Float {
            var clock = AgentOrbClock()
            let start = Date(timeIntervalSinceReferenceDate: 1_000)
            // Let the speed blend settle before measuring.
            for step in 0...30 {
                _ = clock.advance(
                    to: start.addingTimeInterval(Double(step) / 60),
                    activity: activity
                )
            }
            let begin = clock.advance(
                to: start.addingTimeInterval(0.5),
                activity: activity
            )
            var phase = begin
            for step in 1...90 {
                phase = clock.advance(
                    to: start.addingTimeInterval(0.5 + Double(step) / 60),
                    activity: activity
                )
            }
            return phase.yaw - begin.yaw
        }

        let idleAdvance = yawAdvance(activity: .idle)
        let workingAdvance = yawAdvance(activity: .working)
        let streamingAdvance = yawAdvance(activity: .streaming)
        #expect(idleAdvance > 0)
        #expect(workingAdvance > idleAdvance * 5)
        #expect(streamingAdvance > workingAdvance)
        // 1.5 s of yaw at the nominal working rate, allowing for the eased ramp.
        let nominalWorking = 2 * Float.pi * AgentOrbMotion.workingRevolutionsPerSecond * 1.5
        #expect(workingAdvance > nominalWorking * 0.75)
        #expect(workingAdvance < nominalWorking * 1.05)
    }

    @Test("the icosahedron breathes: idle scale pulses more gently than working")
    func breathingScale() {
        func meanRadius(activity: AgentOrbActivity, breathPhase: Float) -> CGFloat {
            var phase = AgentOrbPhase.resting
            phase.yaw = 0.55
            phase.breathPhase = breathPhase
            let frame = AgentOrbProjector.frame(
                phase: phase,
                activity: activity,
                size: CGSize(width: 152, height: 152)
            )
            let total = frame.vertices.reduce(CGFloat(0)) { sum, vertex in
                sum + hypot(vertex.point.x - frame.center.x, vertex.point.y - frame.center.y)
            }
            return total / CGFloat(frame.vertices.count)
        }
        // breathPhase 0 and 2π-1.2 share the same pitch term
        // `sin(breathPhase * 0.5 + 0.3)` but differ in `sin(breathPhase)`.
        func ratio(_ activity: AgentOrbActivity) -> CGFloat {
            meanRadius(activity: activity, breathPhase: 0)
                / meanRadius(activity: activity, breathPhase: 2 * .pi - 1.2)
        }

        let idleAmplitude = AgentOrbActivity.idle.profile.breathAmplitude
        let idlePulse = sin(2 * Float.pi - 1.2)
        let expectedIdle = 1 / (1 + idleAmplitude * idlePulse)
        let idleRatio = ratio(.idle)
        #expect(idlePulse < -0.9)
        #expect(abs(idleRatio - CGFloat(expectedIdle)) < 0.004)
        #expect(idleRatio > 1.04)

        let workingAmplitude = AgentOrbActivity.working.profile.breathAmplitude
        let expectedWorking = 1 / (1 + workingAmplitude * idlePulse)
        let workingRatio = ratio(.working)
        #expect(abs(workingRatio - CGFloat(expectedWorking)) < 0.004)
        // Idle breathing is the most visible; busy states tighten it.
        #expect(abs(idleRatio - 1) > abs(workingRatio - 1))

        let frame = AgentOrbProjector.frame(
            phase: .still(activity: .idle),
            activity: .idle,
            size: CGSize(width: 152, height: 152)
        )
        #expect(frame.breathPulse >= -1 && frame.breathPulse <= 1)
    }

    @Test("only asking turns the orb cyan-blue; every other state stays grey")
    func askingPalette() {
        let asking = AgentOrbActivity.asking
        #expect(asking.isAsking)
        #expect(asking.palette == .asking)
        let cyan = asking.palette
        for color in [cyan.edge, cyan.orbit, cyan.halo, cyan.core] {
            #expect(color.blue > color.red)
            #expect(color.green > color.red)
            #expect(color.blue >= color.green)
        }
        for activity in AgentOrbActivity.allCases where activity != .asking {
            #expect(!activity.isAsking)
            #expect(activity.palette == .monochrome)
            for color in [
                activity.palette.edge,
                activity.palette.orbit,
                activity.palette.halo,
                activity.palette.core,
                activity.palette.backEdge
            ] {
                #expect(color.red == color.green && color.green == color.blue)
            }
            #expect(activity.paintPlan == .hollowWireframe)
        }
        #expect(asking.paintPlan == .hollowWireframe)
    }
}
