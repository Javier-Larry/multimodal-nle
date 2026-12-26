import CoreGraphics
import Foundation
import TimelineCore

struct QuadGeometry {
    let sourceSize: CGSize
    let renderSize: CGSize
    let orientedRect: CGRect
    let orientedWidth: CGFloat
    let orientedHeight: CGFloat
    let width: CGFloat
    let height: CGFloat
    let inverse: CGAffineTransform
    let cosine: CGFloat
    let sine: CGFloat
    let centerX: CGFloat
    let centerY: CGFloat

    init?(
        transform: ClipTransform,
        sourceSize: CGSize,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) {
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            return nil
        }
        let orientedRect = CGRect(origin: .zero, size: sourceSize)
            .applying(preferredTransform)
        let orientedWidth = abs(orientedRect.width)
        let orientedHeight = abs(orientedRect.height)
        guard orientedWidth > 0, orientedHeight > 0 else {
            return nil
        }

        let fit = min(
            renderSize.width / orientedWidth,
            renderSize.height / orientedHeight
        )
        let scale = fit * transform.scale
        let radians = transform.rotationDegrees * .pi / 180
        self.sourceSize = sourceSize
        self.renderSize = renderSize
        self.orientedRect = orientedRect
        self.orientedWidth = orientedWidth
        self.orientedHeight = orientedHeight
        self.width = orientedWidth * scale
        self.height = orientedHeight * scale
        self.inverse = preferredTransform.inverted()
        self.cosine = cos(radians)
        self.sine = sin(radians)
        self.centerX = renderSize.width / 2
            + transform.positionX * renderSize.width
        self.centerY = renderSize.height / 2
            + transform.positionY * renderSize.height
    }

    func point(_ localX: CGFloat, _ localY: CGFloat) -> SIMD2<Float> {
        let rotatedX = localX * cosine - localY * sine + centerX
        let rotatedY = localX * sine + localY * cosine + centerY
        return SIMD2(
            Float(rotatedX / (renderSize.width / 2) - 1),
            Float(1 - rotatedY / (renderSize.height / 2))
        )
    }

    func uv(_ localX: CGFloat, _ localY: CGFloat) -> SIMD2<Float> {
        let world = CGPoint(
            x: localX + orientedRect.minX,
            y: localY + orientedRect.minY
        )
        let natural = world.applying(inverse)
        return SIMD2(
            Float(natural.x / sourceSize.width),
            Float(natural.y / sourceSize.height)
        )
    }
}

struct QuadUniforms {
    var corner0: SIMD2<Float>
    var corner1: SIMD2<Float>
    var corner2: SIMD2<Float>
    var corner3: SIMD2<Float>
    var uv0: SIMD2<Float>
    var uv1: SIMD2<Float>
    var uv2: SIMD2<Float>
    var uv3: SIMD2<Float>

    static let zero = QuadUniforms(
        corner0: .zero,
        corner1: .zero,
        corner2: .zero,
        corner3: .zero,
        uv0: .zero,
        uv1: .zero,
        uv2: .zero,
        uv3: .zero
    )

    static let fullFrame = QuadUniforms(
        corner0: SIMD2(-1, 1),
        corner1: SIMD2(1, 1),
        corner2: SIMD2(-1, -1),
        corner3: SIMD2(1, -1),
        uv0: SIMD2(0, 0),
        uv1: SIMD2(1, 0),
        uv2: SIMD2(0, 1),
        uv3: SIMD2(1, 1)
    )
}

struct FragmentUniforms {
    var opacity: Float
    var wipeProgress: Float
    var hasWipe: Int32
    var hasMask: Float
}

struct TransitionUniforms {
    var progress: Float
    var kind: Int32
    var fromScale: SIMD2<Float>
    var fromOffset: SIMD2<Float>
    var toScale: SIMD2<Float>
    var toOffset: SIMD2<Float>
    var hasFromMask: Float
    var hasToMask: Float
}

/// Mirrors the uniform struct in the shader; float4 keeps 16-byte alignment. Keeping flags as floats
/// avoids the padding rules that `Int32` would trigger between mixed fields.
struct ColorUniforms {
    var exposure: Float
    var contrast: Float
    var saturation: Float
    var temperature: Float
    var tint: Float
    var lutStrength: Float
    var hasLUT: Float
    var reserved: Float
    var keyRed: Float
    var keyGreen: Float
    var keyBlue: Float
    var keyTolerance: Float
    var keySoftness: Float
    var keySpill: Float
    var hasKey: Float
    var keyReserved: Float
    var lift: SIMD4<Float>
    var gamma: SIMD4<Float>
    var gain: SIMD4<Float>
    var secondaryLift: SIMD4<Float>
    var secondaryGamma: SIMD4<Float>
    var secondaryGain: SIMD4<Float>
    var qualifierA: SIMD4<Float>
    var qualifierB: SIMD4<Float>
    var secondaryParams: SIMD4<Float>
    var secondaryParams2: SIMD4<Float>

    // swiftlint:disable:next function_body_length
    init(
        color: ClipColorGrade,
        lut: LUTTable?,
        strength: Float,
        chromaKey: ClipChromaKey?,
        secondary: ClipSecondaryGrade? = nil
    ) {
        exposure = Float(color.exposure)
        contrast = Float(color.contrast)
        saturation = Float(color.saturation)
        temperature = Float(color.temperature)
        tint = Float(color.tint)
        lutStrength = lut == nil ? 0 : strength
        hasLUT = lut == nil ? 0 : 1
        reserved = (color.curves?.isIdentity ?? true) ? 0 : 1
        keyRed = Float(chromaKey?.keyColor.red ?? 0)
        keyGreen = Float(chromaKey?.keyColor.green ?? 1)
        keyBlue = Float(chromaKey?.keyColor.blue ?? 0)
        keyTolerance = Float(chromaKey?.tolerance ?? 0)
        keySoftness = Float(chromaKey?.softness ?? 0)
        keySpill = Float(chromaKey?.spill ?? 0)
        hasKey = chromaKey == nil ? 0 : 1
        keyReserved = 0
        lift = SIMD4(
            Float(color.lift.red),
            Float(color.lift.green),
            Float(color.lift.blue),
            0
        )
        gamma = SIMD4(
            Float(color.gamma.red),
            Float(color.gamma.green),
            Float(color.gamma.blue),
            0
        )
        gain = SIMD4(
            Float(color.gain.red),
            Float(color.gain.green),
            Float(color.gain.blue),
            0
        )
        let secondaryColor = secondary?.grade ?? .identity
        secondaryLift = SIMD4(
            Float(secondaryColor.lift.red),
            Float(secondaryColor.lift.green),
            Float(secondaryColor.lift.blue),
            0
        )
        secondaryGamma = SIMD4(
            Float(secondaryColor.gamma.red),
            Float(secondaryColor.gamma.green),
            Float(secondaryColor.gamma.blue),
            0
        )
        secondaryGain = SIMD4(
            Float(secondaryColor.gain.red),
            Float(secondaryColor.gain.green),
            Float(secondaryColor.gain.blue),
            0
        )
        qualifierA = SIMD4(
            Float(secondary?.hueCenter ?? 0),
            Float(secondary?.hueWidth ?? 0),
            Float(secondary?.softness ?? 0),
            secondary == nil ? 0 : 1
        )
        qualifierB = SIMD4(
            Float(secondary?.saturationLow ?? 0),
            Float(secondary?.saturationHigh ?? 1),
            Float(secondary?.luminanceLow ?? 0),
            Float(secondary?.luminanceHigh ?? 1)
        )
        secondaryParams = SIMD4(
            Float(secondaryColor.exposure),
            Float(secondaryColor.contrast),
            Float(secondaryColor.saturation),
            Float(secondaryColor.temperature)
        )
        secondaryParams2 = SIMD4(
            Float(secondaryColor.tint),
            (secondary?.invert ?? false) ? 1 : 0,
            0,
            0
        )
    }
}

struct TransitionColorUniforms {
    var fromColor: ColorUniforms
    var toColor: ColorUniforms
}
