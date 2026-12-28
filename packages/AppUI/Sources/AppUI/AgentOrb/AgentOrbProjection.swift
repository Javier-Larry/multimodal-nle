// swiftlint:disable file_length
import CoreGraphics
import Foundation
import simd

struct AgentOrbProjectedFace: Equatable {
    let points: [CGPoint]
    let depth: Float
    let shade: Float
    let rim: Float
}

struct AgentOrbProjectedEdge: Equatable {
    let start: CGPoint
    let end: CGPoint
    let depth: Float
    let alpha: Float
}

struct AgentOrbProjectedVertex: Equatable {
    let point: CGPoint
    let depth: Float
    let alpha: Float
}

struct AgentOrbOrbitPath: Equatable {
    let points: [CGPoint]
    let isTrail: Bool
    let alpha: Float
    let width: CGFloat
}

struct AgentOrbOrbitNode: Equatable {
    let point: CGPoint
    let radius: CGFloat
}

struct AgentOrbFrame: Equatable {
    let canvasSize: CGSize
    let center: CGPoint
    let coreRadius: CGFloat
    let haloRadius: CGFloat
    let faces: [AgentOrbProjectedFace]
    let edges: [AgentOrbProjectedEdge]
    let backEdges: [AgentOrbProjectedEdge]
    let vertices: [AgentOrbProjectedVertex]
    let backOrbits: [AgentOrbOrbitPath]
    let frontOrbits: [AgentOrbOrbitPath]
    let backNodes: [AgentOrbOrbitNode]
    let frontNodes: [AgentOrbOrbitNode]
    let glow: Float
    /// Signed breath amount in `-1...1`; the radial scale is
    /// `1 + activity.profile.breathAmplitude * breathPulse`.
    let breathPulse: Float
    let activity: AgentOrbActivity
    let showOrbits: Bool
    let highDetail: Bool
}

/// Pure projection of the icosahedron and its orbits. Every rendered state is
/// reproducible from `(phase, activity, size)`; no Core Animation or SceneKit
/// state sits between the model and the pixels.
enum AgentOrbProjector {
    static let cameraDistance: Float = 4.2
    static let focalLength: Float = 1 / tan(18 * .pi / 180)
    static let keyLight = simd_normalize(SIMD3<Float>(-0.64, 0.72, 0.34))
    static let fillLight = simd_normalize(SIMD3<Float>(0.7, -0.2, 0.5))

    // swiftlint:disable:next function_body_length
    static func frame(
        phase: AgentOrbPhase,
        activity: AgentOrbActivity,
        size: CGSize,
        mesh: AgentOrbMesh = .icosahedron
    ) -> AgentOrbFrame {
        let minDimension = Float(min(size.width, size.height))
        guard minDimension > 0 else {
            return emptyFrame(size: size, activity: activity)
        }
        let showOrbits = minDimension >= 64
        let highDetail = minDimension >= 96
        let fitFraction: Float = showOrbits ? 0.33 : 0.38
        let coreRadius = CGFloat(fitFraction * minDimension)
        let silhouette = focalLength / sqrt(cameraDistance * cameraDistance - 1)
        let unit = coreRadius / CGFloat(silhouette)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let rotation = rotationMatrix(for: phase)
        let breathPulse = sin(phase.breathPhase)
        let breath = 1 + activity.profile.breathAmplitude * breathPulse
        let projected = projectVertices(
            mesh.vertices,
            rotation: rotation,
            breath: breath,
            center: center,
            unit: unit
        )
        let posedFaces = poseFaces(
            mesh: mesh,
            rotation: rotation,
            breath: breath,
            vertices: projected
        )
        let edgeProjection = makeEdges(
            mesh: mesh,
            faces: posedFaces,
            vertices: projected
        )
        let frontFaces = posedFaces
            .filter(\.isFront)
            .sorted { $0.depth > $1.depth }
            .map {
                AgentOrbProjectedFace(
                    points: $0.points,
                    depth: $0.depth,
                    shade: $0.shade,
                    rim: $0.rim
                )
            }
        let orbits = showOrbits
            ? projectOrbits(
                mesh: mesh,
                phase: phase,
                center: center,
                unit: unit,
                minDimension: minDimension
            )
            : OrbitProjection()
        return AgentOrbFrame(
            canvasSize: size,
            center: center,
            coreRadius: coreRadius,
            haloRadius: size.width / 2,
            faces: frontFaces,
            edges: edgeProjection.visible,
            backEdges: edgeProjection.hidden,
            vertices: vertexSamples(mesh: mesh, faces: posedFaces, vertices: projected),
            backOrbits: orbits.backPaths,
            frontOrbits: orbits.frontPaths,
            backNodes: orbits.backNodes,
            frontNodes: orbits.frontNodes,
            glow: phase.glow,
            breathPulse: breathPulse,
            activity: activity,
            showOrbits: showOrbits,
            highDetail: highDetail
        )
    }

    private static func emptyFrame(
        size: CGSize,
        activity: AgentOrbActivity
    ) -> AgentOrbFrame {
        AgentOrbFrame(
            canvasSize: size,
            center: CGPoint(x: size.width / 2, y: size.height / 2),
            coreRadius: 0,
            haloRadius: 0,
            faces: [],
            edges: [],
            backEdges: [],
            vertices: [],
            backOrbits: [],
            frontOrbits: [],
            backNodes: [],
            frontNodes: [],
            glow: 0,
            breathPulse: 0,
            activity: activity,
            showOrbits: false,
            highDetail: false
        )
    }

    private static func rotationMatrix(for phase: AgentOrbPhase) -> simd_float3x3 {
        let pitch = -0.28 + 0.07 * sin(phase.breathPhase * 0.5 + 0.3)
        let roll = 0.06 * sin(phase.orbitPhase)
        return simd_mul(
            rotationY(phase.yaw),
            simd_mul(rotationX(pitch), rotationZ(roll))
        )
    }

    private static func rotationX(_ angle: Float) -> simd_float3x3 {
        let cosine = cos(angle)
        let sine = sin(angle)
        return simd_float3x3(
            SIMD3<Float>(1, 0, 0),
            SIMD3<Float>(0, cosine, sine),
            SIMD3<Float>(0, -sine, cosine)
        )
    }

    private static func rotationY(_ angle: Float) -> simd_float3x3 {
        let cosine = cos(angle)
        let sine = sin(angle)
        return simd_float3x3(
            SIMD3<Float>(cosine, 0, -sine),
            SIMD3<Float>(0, 1, 0),
            SIMD3<Float>(sine, 0, cosine)
        )
    }

    private static func rotationZ(_ angle: Float) -> simd_float3x3 {
        let cosine = cos(angle)
        let sine = sin(angle)
        return simd_float3x3(
            SIMD3<Float>(cosine, sine, 0),
            SIMD3<Float>(-sine, cosine, 0),
            SIMD3<Float>(0, 0, 1)
        )
    }

    private static func projectWorld(
        _ world: SIMD3<Float>,
        center: CGPoint,
        unit: CGFloat
    ) -> CGPoint {
        let depth = max(cameraDistance - world.z, 0.1)
        let scale = focalLength / depth
        return CGPoint(
            x: center.x + CGFloat(world.x * scale) * unit,
            y: center.y - CGFloat(world.y * scale) * unit
        )
    }

    private static func projectVertices(
        _ vertices: [SIMD3<Float>],
        rotation: simd_float3x3,
        breath: Float,
        center: CGPoint,
        unit: CGFloat
    ) -> [VertexSample] {
        vertices.map { vertex in
            let world = rotation * (vertex * breath)
            return VertexSample(
                point: projectWorld(world, center: center, unit: unit),
                depth: max(cameraDistance - world.z, 0.1),
                world: world
            )
        }
    }

    private static func poseFaces(
        mesh: AgentOrbMesh,
        rotation: simd_float3x3,
        breath: Float,
        vertices: [VertexSample]
    ) -> [PosedFace] {
        mesh.faces.map { face in
            let normal = rotation * face.normal
            let centroid = rotation * (face.centroid * breath)
            let depth = max(cameraDistance - centroid.z, 0.1)
            let frontness = min(1, max(0, normal.z))
            let key = max(0, simd_dot(normal, keyLight))
            let fill = max(0, simd_dot(normal, fillLight))
            let rim = pow(1 - frontness, 2)
            let shade = min(1, max(0, 0.12 + 0.84 * key + 0.16 * fill + 0.18 * rim))
            let points = [face.first, face.second, face.third].map {
                vertices[$0].point
            }
            return PosedFace(
                points: points,
                depth: depth,
                shade: shade,
                rim: rim,
                frontness: frontness,
                isFront: normal.z > 0.001
            )
        }
    }

    private static func makeEdges(
        mesh: AgentOrbMesh,
        faces: [PosedFace],
        vertices: [VertexSample]
    ) -> EdgeProjection {
        var projection = EdgeProjection()
        for edge in mesh.edges {
            let first = faces[edge.firstFace]
            let second = faces[edge.secondFace]
            let start = vertices[edge.first]
            let end = vertices[edge.second]
            let projected = AgentOrbProjectedEdge(
                start: start.point,
                end: end.point,
                depth: (start.depth + end.depth) / 2,
                alpha: first.isFront || second.isFront
                    ? 0.48 + 0.47 * (first.isFront ? first.frontness : second.frontness)
                    : 0.16
            )
            if first.isFront || second.isFront {
                projection.visible.append(projected)
            } else {
                projection.hidden.append(projected)
            }
        }
        return projection
    }

    /// Small points at every vertex; the back half stays faint so the wireframe
    /// reads as a hollow shell instead of a solid object.
    private static func vertexSamples(
        mesh: AgentOrbMesh,
        faces: [PosedFace],
        vertices: [VertexSample]
    ) -> [AgentOrbProjectedVertex] {
        var frontness = Array(repeating: Float(-1), count: vertices.count)
        for (index, face) in mesh.faces.enumerated() where faces[index].isFront {
            let value = max(0.5, faces[index].frontness)
            for vertex in [face.first, face.second, face.third] {
                frontness[vertex] = max(frontness[vertex], value)
            }
        }
        return vertices.enumerated()
            .map { index, vertex in
                AgentOrbProjectedVertex(
                    point: vertex.point,
                    depth: vertex.depth,
                    alpha: frontness[index] < 0 ? 0.22 : 0.36 + 0.6 * frontness[index]
                )
            }
            .sorted { first, second in
                first.point.y == second.point.y
                    ? first.point.x < second.point.x
                    : first.point.y < second.point.y
            }
    }
}

private struct VertexSample {
    let point: CGPoint
    let depth: Float
    let world: SIMD3<Float>
}

private struct EdgeProjection {
    var visible: [AgentOrbProjectedEdge] = []
    var hidden: [AgentOrbProjectedEdge] = []
}

private struct PosedFace {
    let points: [CGPoint]
    let depth: Float
    let shade: Float
    let rim: Float
    let frontness: Float
    let isFront: Bool
}

private extension AgentOrbProjector {
    struct OrbitProjection {
        var backPaths: [AgentOrbOrbitPath] = []
        var frontPaths: [AgentOrbOrbitPath] = []
        var backNodes: [AgentOrbOrbitNode] = []
        var frontNodes: [AgentOrbOrbitNode] = []
    }

    struct WorldSample {
        let world: SIMD3<Float>
        let point: CGPoint
    }

    static func projectOrbits(
        mesh: AgentOrbMesh,
        phase: AgentOrbPhase,
        center: CGPoint,
        unit: CGFloat,
        minDimension: Float
    ) -> OrbitProjection {
        var result = OrbitProjection()
        for orbit in mesh.orbits {
            let ring = orbitSamples(
                orbit: orbit,
                phase: phase,
                center: center,
                unit: unit
            )
            appendBaseRing(ring, minDimension: minDimension, to: &result)
            appendNodeAndTrail(
                orbit: orbit,
                phase: phase,
                center: center,
                unit: unit,
                minDimension: minDimension,
                to: &result
            )
        }
        return result
    }

    static func orbitTransform(_ orbit: AgentOrbOrbit) -> simd_float3x3 {
        simd_mul(
            rotationY(orbit.tiltY),
            simd_mul(rotationX(orbit.tiltX), rotationZ(orbit.tiltZ))
        )
    }

    static func orbitPoint(
        orbit: AgentOrbOrbit,
        angle: Float,
        phase: AgentOrbPhase,
        center: CGPoint,
        unit: CGFloat
    ) -> WorldSample {
        let breath = 1 + 0.018 * sin(phase.orbitPhase - 0.6)
        let local = SIMD3<Float>(
            cos(angle) * orbit.radius * breath,
            sin(angle) * orbit.radius * breath,
            0
        )
        let world = orbitTransform(orbit) * local
        return WorldSample(
            world: world,
            point: projectWorld(world, center: center, unit: unit)
        )
    }

    static func orbitSamples(
        orbit: AgentOrbOrbit,
        phase: AgentOrbPhase,
        center: CGPoint,
        unit: CGFloat
    ) -> [WorldSample] {
        let count = 72
        return (0...count).map { index in
            let angle = Float(index) / Float(count) * 2 * .pi
            return orbitPoint(
                orbit: orbit,
                angle: angle,
                phase: phase,
                center: center,
                unit: unit
            )
        }
    }

    static func appendBaseRing(
        _ ring: [WorldSample],
        minDimension: Float,
        to result: inout OrbitProjection
    ) {
        let width = max(0.7, CGFloat(minDimension * 0.006))
        result.backPaths.append(
            AgentOrbOrbitPath(
                points: ring.map(\.point),
                isTrail: false,
                alpha: 0.12,
                width: width
            )
        )
        for arc in frontArcs(ring) {
            result.frontPaths.append(
                AgentOrbOrbitPath(
                    points: arc,
                    isTrail: false,
                    alpha: 0.26,
                    width: width
                )
            )
        }
    }

    static func frontArcs(_ ring: [WorldSample]) -> [[CGPoint]] {
        var arcs: [[CGPoint]] = []
        var current: [CGPoint] = []
        for index in 0..<(ring.count - 1) {
            let start = ring[index]
            let end = ring[index + 1]
            let isFront = (start.world.z + end.world.z) * 0.5 > 0
            if isFront {
                if current.isEmpty {
                    current = [start.point]
                }
                current.append(end.point)
            } else if !current.isEmpty {
                arcs.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            arcs.append(current)
        }
        return arcs
    }

    // swiftlint:disable:next function_parameter_count
    static func appendNodeAndTrail(
        orbit: AgentOrbOrbit,
        phase: AgentOrbPhase,
        center: CGPoint,
        unit: CGFloat,
        minDimension: Float,
        to result: inout OrbitProjection
    ) {
        let nodeAngle = phase.orbitPhase * orbit.nodeRate + orbit.phase
        let node = orbitPoint(
            orbit: orbit,
            angle: nodeAngle,
            phase: phase,
            center: center,
            unit: unit
        )
        let nodeRadius = max(1.2, CGFloat(minDimension * 0.014))
        let nodeEntry = AgentOrbOrbitNode(point: node.point, radius: nodeRadius)
        if node.world.z > 0 {
            result.frontNodes.append(nodeEntry)
        } else {
            result.backNodes.append(nodeEntry)
        }

        let direction: Float = orbit.nodeRate >= 0 ? -1 : 1
        let trailWidth = max(1.0, CGFloat(minDimension * 0.009))
        let chunks: [(range: Range<Int>, alpha: Float)] = [
            (0..<4, 0.55),
            (4..<8, 0.3),
            (8..<13, 0.13)
        ]
        for chunk in chunks {
            let points = orbitTrail(
                orbit: orbit,
                nodeAngle: nodeAngle,
                direction: direction,
                range: chunk.range,
                phase: phase,
                center: center,
                unit: unit
            )
            let averageZ = points.reduce(Float(0)) { $0 + $1.world.z } / Float(points.count)
            let path = AgentOrbOrbitPath(
                points: points.map(\.point),
                isTrail: true,
                alpha: chunk.alpha,
                width: trailWidth
            )
            if averageZ > 0 {
                result.frontPaths.append(path)
            } else {
                result.backPaths.append(path)
            }
        }
    }

    // swiftlint:disable:next function_parameter_count
    static func orbitTrail(
        orbit: AgentOrbOrbit,
        nodeAngle: Float,
        direction: Float,
        range: Range<Int>,
        phase: AgentOrbPhase,
        center: CGPoint,
        unit: CGFloat
    ) -> [WorldSample] {
        range.map { step in
            let angle = nodeAngle + direction * Float(step) * 0.075
            return orbitPoint(
                orbit: orbit,
                angle: angle,
                phase: phase,
                center: center,
                unit: unit
            )
        }
    }
}
