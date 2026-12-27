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
        #expect(frame.backEdges.allSatisfy { $0.alpha <= 0.12 })
        #expect(!frame.glintPoints.isEmpty)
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
        #expect(afterBlend.yawSpeed > 0.06)
        #expect(afterBlend.yawSpeed < 0.24)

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
