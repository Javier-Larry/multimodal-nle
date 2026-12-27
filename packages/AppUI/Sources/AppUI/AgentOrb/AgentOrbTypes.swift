import Foundation
import simd

struct AgentOrbProfile: Equatable, Sendable {
    let revolutionsPerSecond: Float
    let breathHz: Float
    let orbitHz: Float
    let glow: Float
    let usesHighFrameRate: Bool
}

enum AgentOrbActivity: Equatable, Sendable {
    case idle
    case working
    case streaming
    case attention

    var profile: AgentOrbProfile {
        switch self {
        case .idle:
            AgentOrbProfile(
                revolutionsPerSecond: 0.06,
                breathHz: 0.16,
                orbitHz: 0.035,
                glow: 0.55,
                usesHighFrameRate: false
            )
        case .working:
            AgentOrbProfile(
                revolutionsPerSecond: 0.16,
                breathHz: 0.26,
                orbitHz: 0.08,
                glow: 0.85,
                usesHighFrameRate: true
            )
        case .streaming:
            AgentOrbProfile(
                revolutionsPerSecond: 0.24,
                breathHz: 0.38,
                orbitHz: 0.11,
                glow: 1,
                usesHighFrameRate: true
            )
        case .attention:
            AgentOrbProfile(
                revolutionsPerSecond: 0.03,
                breathHz: 0.12,
                orbitHz: 0.02,
                glow: 0.68,
                usesHighFrameRate: false
            )
        }
    }
}

struct AgentOrbFace: Equatable, Sendable {
    let first: Int
    let second: Int
    let third: Int
    let normal: SIMD3<Float>
    let centroid: SIMD3<Float>
}

struct AgentOrbEdge: Equatable, Sendable {
    let first: Int
    let second: Int
    let firstFace: Int
    let secondFace: Int
}

struct AgentOrbOrbit: Equatable, Sendable {
    let radius: Float
    let tiltX: Float
    let tiltY: Float
    let tiltZ: Float
    let phase: Float
    let nodeRate: Float
}

/// Icosahedron mesh and the three orbital paths. It is built from the golden
/// ratio and verified by topology instead of hand-typed triangle tables.
struct AgentOrbMesh: Sendable {
    let vertices: [SIMD3<Float>]
    let faces: [AgentOrbFace]
    let edges: [AgentOrbEdge]
    let orbits: [AgentOrbOrbit]

    static let icosahedron = AgentOrbMesh(orbits: standardOrbits)

    static let standardOrbits: [AgentOrbOrbit] = [
        AgentOrbOrbit(
            radius: 1.26,
            tiltX: 0.92,
            tiltY: 0.18,
            tiltZ: 0.32,
            phase: 0.2,
            nodeRate: 0.85
        ),
        AgentOrbOrbit(
            radius: 1.35,
            tiltX: 0.3,
            tiltY: 0.52,
            tiltZ: -0.55,
            phase: 2.24,
            nodeRate: -0.68
        ),
        AgentOrbOrbit(
            radius: 1.44,
            tiltX: 1.16,
            tiltY: -0.28,
            tiltZ: 0.86,
            phase: 4.12,
            nodeRate: 0.54
        )
    ]

    init(orbits: [AgentOrbOrbit]) {
        let points = Self.baseVertices()
        let minDistance = Self.minimumEdgeLength(in: points)
        let builtFaces = Self.buildFaces(vertices: points, edgeLength: minDistance)
        self.vertices = points
        self.faces = builtFaces
        self.edges = Self.buildEdges(vertices: points, faces: builtFaces)
        self.orbits = orbits
    }

    private static func baseVertices() -> [SIMD3<Float>] {
        let phi = Float((1 + sqrt(5.0)) / 2)
        var raw: [SIMD3<Float>] = []
        for firstSign: Float in [-1, 1] {
            for secondSign: Float in [-1, 1] {
                raw.append(SIMD3<Float>(0, firstSign, secondSign * phi))
                raw.append(SIMD3<Float>(firstSign, secondSign * phi, 0))
                raw.append(SIMD3<Float>(firstSign * phi, 0, secondSign))
            }
        }
        return raw.map { simd_normalize($0) }
    }

    private static func minimumEdgeLength(in vertices: [SIMD3<Float>]) -> Float {
        var minimum = Float.greatestFiniteMagnitude
        for first in 0..<vertices.count {
            for second in (first + 1)..<vertices.count {
                let distance = simd_distance(vertices[first], vertices[second])
                minimum = min(minimum, distance)
            }
        }
        return minimum
    }

    private static func buildFaces(
        vertices: [SIMD3<Float>],
        edgeLength: Float
    ) -> [AgentOrbFace] {
        var result: [AgentOrbFace] = []
        let tolerance: Float = 0.001
        for first in 0..<vertices.count {
            for second in (first + 1)..<vertices.count {
                for third in (second + 1)..<vertices.count {
                    let pairs = [
                        (first, second),
                        (second, third),
                        (third, first)
                    ]
                    let isTriangle = pairs.allSatisfy { pair in
                        abs(simd_distance(vertices[pair.0], vertices[pair.1]) - edgeLength) < tolerance
                    }
                    guard isTriangle else { continue }
                    result.append(Self.makeFace(first, second, third, vertices))
                }
            }
        }
        return result
    }

    private static func makeFace(
        _ first: Int,
        _ second: Int,
        _ third: Int,
        _ vertices: [SIMD3<Float>]
    ) -> AgentOrbFace {
        var secondIndex = second
        var thirdIndex = third
        let centroid = (vertices[first] + vertices[second] + vertices[third]) / 3
        var normal = simd_normalize(
            simd_cross(
                vertices[second] - vertices[first],
                vertices[third] - vertices[first]
            )
        )
        if simd_dot(normal, centroid) < 0 {
            swap(&secondIndex, &thirdIndex)
            normal = -normal
        }
        return AgentOrbFace(
            first: first,
            second: secondIndex,
            third: thirdIndex,
            normal: normal,
            centroid: centroid
        )
    }

    private static func buildEdges(
        vertices: [SIMD3<Float>],
        faces: [AgentOrbFace]
    ) -> [AgentOrbEdge] {
        var adjacency: [EdgeKey: [Int]] = [:]
        for (index, face) in faces.enumerated() {
            let pairs = [
                (face.first, face.second),
                (face.second, face.third),
                (face.third, face.first)
            ]
            for pair in pairs {
                let key = EdgeKey(pair.0, pair.1)
                adjacency[key, default: []].append(index)
            }
        }
        return adjacency.compactMap { key, faceIndices in
            guard faceIndices.count == 2 else { return nil }
            return AgentOrbEdge(
                first: key.low,
                second: key.high,
                firstFace: faceIndices[0],
                secondFace: faceIndices[1]
            )
        }
        .sorted {
            $0.first == $1.first ? $0.second < $1.second : $0.first < $1.first
        }
    }
}

private struct EdgeKey: Hashable {
    let low: Int
    let high: Int

    init(_ first: Int, _ second: Int) {
        low = min(first, second)
        high = max(first, second)
    }
}
