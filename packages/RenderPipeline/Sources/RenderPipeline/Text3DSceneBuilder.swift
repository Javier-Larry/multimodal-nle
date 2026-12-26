// swiftlint:disable function_body_length type_body_length
import AppKit
import CoreGraphics
import Foundation
import SceneKit
import simd
import TimelineCore

/// A built SceneKit text scene. Kept on the main actor because SceneKit
/// objects are not Sendable; the renderer only touches it synchronously.
@MainActor
struct Text3DScene {
    let scene: SCNScene
    let cameraNode: SCNNode
    let textRoot: SCNNode
    let geometryNodes: [SCNNode]
    let fitDistance: CGFloat
    let contentSize: CGSize
    let cameraMove: Text3DCameraMove

    func positionCamera(progress: Double) {
        let clamped = min(max(progress, 0), 1)
        let eased = clamped * clamped * (3 - 2 * clamped)
        let fraction = CGFloat(eased)
        let distance = fitDistance
        var position = SCNVector3(0, 0, distance)
        switch cameraMove {
        case .pushIn:
            position = SCNVector3(
                sinCGFloat(0.06 * fraction) * distance,
                0.05 * distance * sinCGFloat(fraction * 2),
                distance * (1.34 - 0.38 * fraction)
            )
        case .pullOut:
            position = SCNVector3(
                -0.05 * distance * fraction,
                0.04 * distance * sinCGFloat(fraction * 2),
                distance * (0.96 + 0.38 * fraction)
            )
        case .orbit:
            let angle = (-20 + 40 * fraction) * .pi / 180
            position = SCNVector3(
                sinCGFloat(angle) * distance,
                0.07 * distance,
                cosCGFloat(angle) * distance
            )
        case .tilt:
            position = SCNVector3(
                0.05 * distance * sinCGFloat(fraction * 2),
                (-0.26 + 0.52 * fraction) * distance,
                0.96 * distance
            )
        case .dramatic:
            let angle = (-24 + 10 * fraction) * .pi / 180
            position = SCNVector3(
                sinCGFloat(angle) * distance,
                (0.2 - 0.06 * fraction) * distance,
                cosCGFloat(angle) * distance
            )
        }
        // Compute an absolute look-at basis instead of using SCNNode.look(at:)
        // so repeated camera moves do not depend on the previous orientation.
        let eye = SIMD3<Float>(Float(position.x), Float(position.y), Float(position.z))
        let zAxis = simd_normalize(eye)
        let xAxis = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), zAxis))
        let yAxis = simd_cross(zAxis, xAxis)
        var transform = matrix_identity_float4x4
        transform.columns.0 = SIMD4<Float>(xAxis, 0)
        transform.columns.1 = SIMD4<Float>(yAxis, 0)
        transform.columns.2 = SIMD4<Float>(zAxis, 0)
        transform.columns.3 = SIMD4<Float>(eye, 1)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true
        cameraNode.simdTransform = transform
        SCNTransaction.commit()
    }

    private func sinCGFloat(_ value: CGFloat) -> CGFloat {
        CGFloat(sin(Double(value)))
    }

    private func cosCGFloat(_ value: CGFloat) -> CGFloat {
        CGFloat(cos(Double(value)))
    }
}

private struct LineGeometry {
    let node: SCNNode
    let center: SCNVector3
    let size: CGSize
}

@MainActor
enum Text3DSceneBuilder {
    static func build(_ spec: Text3DSpec) throws -> Text3DScene {
        let font = try resolveFont(spec.fontName)
        let material = makeMaterial(spec)
        let textRoot = SCNNode()
        textRoot.name = "Text3DRoot"
        let lines = spec.text.components(separatedBy: "\n")
        var geometries: [LineGeometry] = []
        var maxWidth: CGFloat = 0
        for line in lines {
            let display = line.isEmpty ? " " : line
            let geometry = SCNText(
                string: display,
                extrusionDepth: CGFloat(spec.extrusionDepth)
            )
            geometry.font = font
            geometry.flatness = 0.25
            geometry.chamferRadius = CGFloat(spec.chamferRadius)
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            let (minBound, maxBound) = node.boundingBox
            let width = CGFloat(maxBound.x - minBound.x)
            let height = CGFloat(maxBound.y - minBound.y)
            let center = SCNVector3(
                (minBound.x + maxBound.x) / 2,
                (minBound.y + maxBound.y) / 2,
                (minBound.z + maxBound.z) / 2
            )
            maxWidth = max(maxWidth, width)
            geometries.append(LineGeometry(
                node: node,
                center: center,
                size: CGSize(width: width, height: height)
            ))
        }
        let maxHeight = geometries.map(\.size.height).max() ?? 1
        let spacing = maxHeight * 0.12
        let totalHeight = geometries.reduce(0) { $0 + $1.size.height }
            + spacing * CGFloat(max(0, geometries.count - 1))
        var cursorTop = totalHeight / 2
        var nodes: [SCNNode] = []
        for item in geometries {
            item.node.position = SCNVector3(
                -item.center.x,
                cursorTop - item.size.height / 2 - item.center.y,
                -item.center.z
            )
            textRoot.addChildNode(item.node)
            nodes.append(item.node)
            cursorTop -= item.size.height + spacing
        }

        let scene = SCNScene()
        scene.rootNode.addChildNode(textRoot)
        if !spec.transparentBackground {
            scene.background.contents = nsColor(spec.backgroundColor)
        }
        addLighting(to: scene)
        let (cameraNode, camera) = makeCamera(spec)
        scene.rootNode.addChildNode(cameraNode)
        let fitDistance = fitCamera(
            camera,
            spec: spec,
            contentSize: CGSize(width: maxWidth, height: totalHeight)
        )
        let built = Text3DScene(
            scene: scene,
            cameraNode: cameraNode,
            textRoot: textRoot,
            geometryNodes: nodes,
            fitDistance: fitDistance,
            contentSize: CGSize(width: maxWidth, height: totalHeight),
            cameraMove: spec.cameraMove
        )
        built.positionCamera(progress: 0)
        return built
    }

    // MARK: - Camera and lights

    private static func makeCamera(_ spec: Text3DSpec) -> (SCNNode, SCNCamera) {
        let camera = SCNCamera()
        camera.fieldOfView = 40
        camera.projectionDirection = .vertical
        camera.zNear = 0.05
        camera.zFar = 100
        if spec.glowIntensity > 0.01 {
            camera.wantsHDR = true
            camera.bloomIntensity = CGFloat(spec.glowIntensity) * 0.7
            camera.bloomThreshold = 0.75
            camera.bloomBlurRadius = 10
            camera.wantsExposureAdaptation = false
        }
        let node = SCNNode()
        node.name = "Text3DCamera"
        node.camera = camera
        return (node, camera)
    }

    private static func fitCamera(
        _ camera: SCNCamera,
        spec: Text3DSpec,
        contentSize: CGSize
    ) -> CGFloat {
        let halfFov = CGFloat(camera.fieldOfView) * .pi / 180 / 2
        let tanVertical = tanCGFloat(halfFov)
        let aspect = CGFloat(spec.width) / CGFloat(spec.height)
        let width = max(contentSize.width, 0.4) * 0.66
        let height = max(contentSize.height, 0.4) * 0.66
        let vertical = height / tanVertical
        let horizontal = width / (tanVertical * max(aspect, 0.01))
        let depth = CGFloat(spec.extrusionDepth + spec.chamferRadius * 2)
        return max(vertical, horizontal, depth) + 0.35
    }

    private static func addLighting(to scene: SCNScene) {
        if let environment = environmentImage() {
            scene.lightingEnvironment.contents = environment
            scene.lightingEnvironment.intensity = 1.1
        }
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = NSColor(white: 1, alpha: 1)
        ambient.intensity = 180
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        scene.rootNode.addChildNode(
            directionalLight(
                color: NSColor(srgbRed: 1, green: 0.96, blue: 0.9, alpha: 1),
                intensity: 1150,
                position: SCNVector3(-2.5, 2.2, 3.5)
            )
        )
        scene.rootNode.addChildNode(
            directionalLight(
                color: NSColor(srgbRed: 0.72, green: 0.84, blue: 1, alpha: 1),
                intensity: 520,
                position: SCNVector3(2.8, -1.0, 2.5)
            )
        )
        scene.rootNode.addChildNode(
            directionalLight(
                color: NSColor(srgbRed: 0.9, green: 0.95, blue: 1, alpha: 1),
                intensity: 850,
                position: SCNVector3(0.6, 1.6, -3.0)
            )
        )
    }

    private static func directionalLight(
        color: NSColor,
        intensity: CGFloat,
        position: SCNVector3
    ) -> SCNNode {
        let light = SCNLight()
        light.type = .directional
        light.color = color
        light.intensity = intensity
        let node = SCNNode()
        node.light = light
        node.position = position
        node.look(at: SCNVector3(0, 0, 0))
        return node
    }

    private static func environmentImage() -> CGImage? {
        let width = 64
        let height = 32
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        let colors = [
            CGColor(red: 0.04, green: 0.06, blue: 0.12, alpha: 1),
            CGColor(red: 0.55, green: 0.66, blue: 0.85, alpha: 1),
            CGColor(red: 0.1, green: 0.14, blue: 0.24, alpha: 1),
            CGColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1)
        ] as CFArray
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: [0, 0.35, 0.7, 1]
        ) else {
            return nil
        }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 0, y: height),
            options: []
        )
        return context.makeImage()
    }

    // MARK: - Font and material

    private static func resolveFont(_ name: String?) throws -> NSFont {
        if let name {
            guard let font = NSFont(name: name, size: 1.0) else {
                throw Text3DError.invalidSpec
            }
            return font
        }
        for candidate in ["PingFangSC-Semibold", "PingFangSC-Medium", "HiraginoSans-W6"] {
            if let font = NSFont(name: candidate, size: 1.0) {
                return font
            }
        }
        return NSFont.systemFont(ofSize: 1.0, weight: .semibold)
    }

    private static func makeMaterial(_ spec: Text3DSpec) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        let accent = spec.accent
        switch spec.material {
        case .chrome:
            material.diffuse.contents = NSColor(
                srgbRed: 0.9, green: 0.93, blue: 0.97, alpha: 1
            )
            material.metalness.contents = NSNumber(value: 1.0)
            material.roughness.contents = NSNumber(value: 0.14)
        case .gold:
            material.diffuse.contents = NSColor(
                srgbRed: 1, green: 0.78, blue: 0.34, alpha: 1
            )
            material.metalness.contents = NSNumber(value: 1.0)
            material.roughness.contents = NSNumber(value: 0.2)
        case .metal:
            material.diffuse.contents = NSColor(
                srgbRed: 0.56, green: 0.62, blue: 0.72, alpha: 1
            )
            material.metalness.contents = NSNumber(value: 0.88)
            material.roughness.contents = NSNumber(value: 0.32)
        case .glass:
            material.diffuse.contents = NSColor(
                srgbRed: CGFloat(accent.red * 0.45 + 0.55),
                green: CGFloat(accent.green * 0.45 + 0.55),
                blue: CGFloat(accent.blue * 0.45 + 0.55),
                alpha: 1
            )
            material.metalness.contents = NSNumber(value: 0.05)
            material.roughness.contents = NSNumber(value: 0.04)
            material.transparency = 0.72
            material.fresnelExponent = 1.4
            material.emission.contents = nsColor(accent)
            material.emission.intensity = 0.22
        case .neon:
            material.diffuse.contents = NSColor(
                srgbRed: CGFloat(accent.red * 0.2),
                green: CGFloat(accent.green * 0.2),
                blue: CGFloat(accent.blue * 0.2),
                alpha: 1
            )
            material.metalness.contents = NSNumber(value: 0)
            material.roughness.contents = NSNumber(value: 0.38)
            material.emission.contents = nsColor(accent)
            material.emission.intensity = CGFloat(1.1 + spec.glowIntensity * 0.8)
        case .matte:
            material.diffuse.contents = NSColor(
                srgbRed: 0.92, green: 0.92, blue: 0.89, alpha: 1
            )
            material.metalness.contents = NSNumber(value: 0)
            material.roughness.contents = NSNumber(value: 0.86)
            material.emission.contents = nsColor(accent)
            material.emission.intensity = 0.06
        }
        return material
    }

    private static func nsColor(_ color: Text3DColor) -> NSColor {
        NSColor(
            srgbRed: CGFloat(color.red),
            green: CGFloat(color.green),
            blue: CGFloat(color.blue),
            alpha: CGFloat(color.alpha)
        )
    }

    private static func tanCGFloat(_ value: CGFloat) -> CGFloat {
        CGFloat(tan(Double(value)))
    }
}

// swiftlint:enable function_body_length type_body_length
