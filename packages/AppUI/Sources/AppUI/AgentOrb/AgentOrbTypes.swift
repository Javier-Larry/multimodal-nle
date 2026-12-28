import Foundation
import simd

struct AgentOrbProfile: Equatable, Sendable {
    let revolutionsPerSecond: Float
    let breathHz: Float
    let orbitHz: Float
    let glow: Float
    let usesHighFrameRate: Bool
    /// Peak scale change of one breath; idle stays gentle (a few percent).
    let breathAmplitude: Float
}

/// Per-state motion constants. Idle drifts slowly with a gentle breath;
/// working and streaming spin fast so progress reads at a glance; asking turns
/// attentively and glows brighter; error (`.attention`) keeps the original
/// slow grey convention.
enum AgentOrbMotion {
    // Idle: one revolution every 20 s, one breath every ~6.25 s.
    static let idleRevolutionsPerSecond: Float = 0.05
    static let idleBreathHz: Float = 0.16
    static let idleOrbitHz: Float = 0.035
    static let idleGlow: Float = 0.55
    static let idleBreathAmplitude: Float = 0.055

    // Working: one revolution every ~1.7 s.
    static let workingRevolutionsPerSecond: Float = 0.58
    static let workingBreathHz: Float = 0.3
    static let workingOrbitHz: Float = 0.2
    static let workingGlow: Float = 0.85
    static let workingBreathAmplitude: Float = 0.028

    // Streaming: one revolution every ~1.16 s.
    static let streamingRevolutionsPerSecond: Float = 0.86
    static let streamingBreathHz: Float = 0.42
    static let streamingOrbitHz: Float = 0.3
    static let streamingGlow: Float = 1
    static let streamingBreathAmplitude: Float = 0.022

    // Asking: an attentive slow turn with a stronger glow.
    static let askingRevolutionsPerSecond: Float = 0.09
    static let askingBreathHz: Float = 0.3
    static let askingOrbitHz: Float = 0.06
    static let askingGlow: Float = 0.92
    static let askingBreathAmplitude: Float = 0.04

    // Error (`.attention`): original slow grey convention.
    static let attentionRevolutionsPerSecond: Float = 0.03
    static let attentionBreathHz: Float = 0.12
    static let attentionOrbitHz: Float = 0.02
    static let attentionGlow: Float = 0.68
    static let attentionBreathAmplitude: Float = 0.03
}

enum AgentOrbActivity: CaseIterable, Equatable, Sendable {
    case idle
    case working
    case streaming
    /// Waiting for the user's answer: the single chromatic state (cyan-blue).
    case asking
    /// Error: keeps the original slow, greyscale convention.
    case attention

    var profile: AgentOrbProfile {
        switch self {
        case .idle:
            AgentOrbProfile(
                revolutionsPerSecond: AgentOrbMotion.idleRevolutionsPerSecond,
                breathHz: AgentOrbMotion.idleBreathHz,
                orbitHz: AgentOrbMotion.idleOrbitHz,
                glow: AgentOrbMotion.idleGlow,
                usesHighFrameRate: false,
                breathAmplitude: AgentOrbMotion.idleBreathAmplitude
            )
        case .working:
            AgentOrbProfile(
                revolutionsPerSecond: AgentOrbMotion.workingRevolutionsPerSecond,
                breathHz: AgentOrbMotion.workingBreathHz,
                orbitHz: AgentOrbMotion.workingOrbitHz,
                glow: AgentOrbMotion.workingGlow,
                usesHighFrameRate: true,
                breathAmplitude: AgentOrbMotion.workingBreathAmplitude
            )
        case .streaming:
            AgentOrbProfile(
                revolutionsPerSecond: AgentOrbMotion.streamingRevolutionsPerSecond,
                breathHz: AgentOrbMotion.streamingBreathHz,
                orbitHz: AgentOrbMotion.streamingOrbitHz,
                glow: AgentOrbMotion.streamingGlow,
                usesHighFrameRate: true,
                breathAmplitude: AgentOrbMotion.streamingBreathAmplitude
            )
        case .asking:
            AgentOrbProfile(
                revolutionsPerSecond: AgentOrbMotion.askingRevolutionsPerSecond,
                breathHz: AgentOrbMotion.askingBreathHz,
                orbitHz: AgentOrbMotion.askingOrbitHz,
                glow: AgentOrbMotion.askingGlow,
                usesHighFrameRate: false,
                breathAmplitude: AgentOrbMotion.askingBreathAmplitude
            )
        case .attention:
            AgentOrbProfile(
                revolutionsPerSecond: AgentOrbMotion.attentionRevolutionsPerSecond,
                breathHz: AgentOrbMotion.attentionBreathHz,
                orbitHz: AgentOrbMotion.attentionOrbitHz,
                glow: AgentOrbMotion.attentionGlow,
                usesHighFrameRate: false,
                breathAmplitude: AgentOrbMotion.attentionBreathAmplitude
            )
        }
    }
}

extension AgentOrbActivity {
    /// Only waiting for the user's answer is allowed a hue.
    var isAsking: Bool {
        self == .asking
    }

    var palette: AgentOrbPalette {
        self == .asking ? .asking : .monochrome
    }

    var paintPlan: AgentOrbPaintPlan {
        .hollowWireframe
    }
}

/// Orb-scoped ask accent: ice-cyan blue, visibly chromatic (B > G > R). Kept
/// out of the shared greyscale `InstrumentColor.orb*` family on purpose so
/// neutral chrome tokens stay R=G=B.
enum AgentOrbColor {
    static let askingEdge = InstrumentRGB(hex: 0x66D9FF)
    static let askingCore = InstrumentRGB(hex: 0xE8FBFF)
    static let askingOrbit = InstrumentRGB(hex: 0x3FA8E8)
    static let askingHalo = InstrumentRGB(hex: 0x2B7FD6)
}

/// Colour family for the orb. Idle/working/streaming/error stay strictly
/// monochrome chrome; asking is the single chromatic exception.
struct AgentOrbPalette: Equatable, Sendable {
    let edge: InstrumentRGB
    let orbit: InstrumentRGB
    let halo: InstrumentRGB
    let core: InstrumentRGB
    let backEdge: InstrumentRGB

    static let monochrome = AgentOrbPalette(
        edge: InstrumentColor.orbGlow,
        orbit: InstrumentColor.orbOrbit,
        halo: InstrumentColor.orbOrbit,
        core: InstrumentColor.orbCore,
        backEdge: InstrumentColor.orbOrbit
    )

    static let asking = AgentOrbPalette(
        edge: AgentOrbColor.askingEdge,
        orbit: AgentOrbColor.askingOrbit,
        halo: AgentOrbColor.askingHalo,
        core: AgentOrbColor.askingCore,
        backEdge: AgentOrbColor.askingOrbit
    )
}

/// Declarative draw contract for a frame. The hollow-wireframe rule lives here
/// so tests can pin it without guessing: strokes, vertex points and soft
/// atmosphere only — never a filled face or triangular facet.
struct AgentOrbPaintPlan: Equatable, Sendable {
    let fillsFaces: Bool
    let strokesEdges: Bool
    let strokesBackEdges: Bool
    let drawsVertexPoints: Bool
    let drawsHalo: Bool
    let drawsCoreGlow: Bool
    let drawsOrbits: Bool

    static let hollowWireframe = AgentOrbPaintPlan(
        fillsFaces: false,
        strokesEdges: true,
        strokesBackEdges: true,
        drawsVertexPoints: true,
        drawsHalo: true,
        drawsCoreGlow: true,
        drawsOrbits: true
    )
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
