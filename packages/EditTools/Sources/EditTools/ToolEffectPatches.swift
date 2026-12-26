import Foundation
import TimelineCore

/// Tool-facing aliases for model enums.
///
/// Tool arguments use `snake_case`, while the timeline JSON keeps its historical
/// `camelCase` keys. Mapping here keeps both surfaces stable.
public enum ToolTransformProperty: String, Codable, Sendable {
    case positionX = "position_x"
    case positionY = "position_y"
    case scale
    case rotationDegrees = "rotation_degrees"
    case opacity

    var model: ClipTransformProperty {
        switch self {
        case .positionX:
            .positionX
        case .positionY:
            .positionY
        case .scale:
            .scale
        case .rotationDegrees:
            .rotationDegrees
        case .opacity:
            .opacity
        }
    }
}

public enum ToolEasing: String, Codable, Sendable {
    case linear
    case easeIn = "ease_in"
    case easeOut = "ease_out"
    case easeInOut = "ease_in_out"

    var model: KeyframeEasing {
        switch self {
        case .linear:
            .linear
        case .easeIn:
            .easeIn
        case .easeOut:
            .easeOut
        case .easeInOut:
            .easeInOut
        }
    }
}

public enum ToolTransitionKind: String, Codable, Sendable {
    case crossDissolve = "cross_dissolve"
    case wipe
    case slide

    var model: TransitionKind {
        switch self {
        case .crossDissolve:
            .crossDissolve
        case .wipe:
            .wipe
        case .slide:
            .slide
        }
    }
}

public struct TransformPatch: Codable, Sendable {
    public let positionX: Double?
    public let positionY: Double?
    public let scale: Double?
    public let rotationDegrees: Double?
    public let opacity: Double?

    public init(
        positionX: Double? = nil,
        positionY: Double? = nil,
        scale: Double? = nil,
        rotationDegrees: Double? = nil,
        opacity: Double? = nil
    ) {
        self.positionX = positionX
        self.positionY = positionY
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.opacity = opacity
    }

    private enum CodingKeys: String, CodingKey {
        case positionX = "position_x"
        case positionY = "position_y"
        case scale
        case rotationDegrees = "rotation_degrees"
        case opacity
    }

    public var hasChange: Bool {
        positionX != nil
            || positionY != nil
            || scale != nil
            || rotationDegrees != nil
            || opacity != nil
    }

    /// Omitted fields keep the clip's current value; nothing is reset silently.
    public func applying(
        to transform: ClipTransform
    ) throws -> ClipTransform {
        let merged = ClipTransform(
            positionX: positionX ?? transform.positionX,
            positionY: positionY ?? transform.positionY,
            scale: scale ?? transform.scale,
            rotationDegrees: rotationDegrees ?? transform.rotationDegrees,
            opacity: opacity ?? transform.opacity
        )
        // Validate here so a bad argument reports invalid_argument instead of
        // surfacing later as a model invariant failure.
        guard
            merged.positionX.isFinite,
            merged.positionY.isFinite,
            merged.scale.isFinite, merged.scale > 0,
            merged.rotationDegrees.isFinite,
            merged.opacity.isFinite, (0...1).contains(merged.opacity)
        else {
            throw TimelineModelError.invalidTransform
        }
        return merged
    }
}

public struct ColorPatch: Codable, Sendable {
    public let exposure: Double?
    public let contrast: Double?
    public let saturation: Double?
    public let temperature: Double?
    public let tint: Double?
    public let lift: ColorGradeRGB?
    public let gamma: ColorGradeRGB?
    public let gain: ColorGradeRGB?

    public init(
        exposure: Double? = nil,
        contrast: Double? = nil,
        saturation: Double? = nil,
        temperature: Double? = nil,
        tint: Double? = nil,
        lift: ColorGradeRGB? = nil,
        gamma: ColorGradeRGB? = nil,
        gain: ColorGradeRGB? = nil
    ) {
        self.exposure = exposure
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.tint = tint
        self.lift = lift
        self.gamma = gamma
        self.gain = gain
    }

    public var hasChange: Bool {
        exposure != nil
            || contrast != nil
            || saturation != nil
            || temperature != nil
            || tint != nil
            || lift != nil
            || gamma != nil
            || gain != nil
    }

    public func applying(
        to color: ClipColorGrade
    ) throws -> ClipColorGrade {
        try ClipColorGrade(
            exposure: exposure ?? color.exposure,
            contrast: contrast ?? color.contrast,
            saturation: saturation ?? color.saturation,
            temperature: temperature ?? color.temperature,
            tint: tint ?? color.tint,
            lift: lift ?? color.lift,
            gamma: gamma ?? color.gamma,
            gain: gain ?? color.gain,
            curves: color.curves
        )
    }
}

public struct AudioKeyframePatch: Codable, Sendable {
    public let time: RationalTime
    public let gain: Double
    public let easing: ToolEasing?

    public init(time: RationalTime, gain: Double, easing: ToolEasing? = nil) {
        self.time = time
        self.gain = gain
        self.easing = easing
    }

    func model() throws -> AudioKeyframe {
        try AudioKeyframe(
            time: time,
            gain: gain,
            easing: easing?.model ?? .linear
        )
    }
}

public struct AudioPatch: Codable, Sendable {
    public let gain: Double?
    public let fadeIn: RationalTime?
    public let fadeOut: RationalTime?
    public let volumeKeyframes: [AudioKeyframePatch]?

    public init(
        gain: Double? = nil,
        fadeIn: RationalTime? = nil,
        fadeOut: RationalTime? = nil,
        volumeKeyframes: [AudioKeyframePatch]? = nil
    ) {
        self.gain = gain
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.volumeKeyframes = volumeKeyframes
    }

    private enum CodingKeys: String, CodingKey {
        case gain
        case fadeIn = "fade_in"
        case fadeOut = "fade_out"
        case volumeKeyframes = "volume_keyframes"
    }

    public var hasChange: Bool {
        gain != nil
            || fadeIn != nil
            || fadeOut != nil
            || volumeKeyframes != nil
    }

    /// An empty `volume_keyframes` array clears automation; omitting it keeps it.
    public func applying(
        to audio: ClipAudioSettings
    ) throws -> ClipAudioSettings {
        try ClipAudioSettings(
            gain: gain ?? audio.gain,
            fadeIn: fadeIn ?? audio.fadeIn,
            fadeOut: fadeOut ?? audio.fadeOut,
            volumeKeyframes: try volumeKeyframes?.map { try $0.model() }
                ?? audio.volumeKeyframes
        )
    }
}

public struct TransformKeyframePatch: Codable, Sendable {
    public let time: RationalTime
    public let value: Double
    public let easing: ToolEasing?

    public init(time: RationalTime, value: Double, easing: ToolEasing? = nil) {
        self.time = time
        self.value = value
        self.easing = easing
    }

    func model() throws -> TransformKeyframe {
        try TransformKeyframe(
            time: time,
            value: value,
            easing: easing?.model ?? .linear
        )
    }
}

public struct TransformTrackPatch: Codable, Sendable {
    public let property: ToolTransformProperty
    public let keyframes: [TransformKeyframePatch]

    public init(
        property: ToolTransformProperty,
        keyframes: [TransformKeyframePatch]
    ) {
        self.property = property
        self.keyframes = keyframes
    }

    func model() throws -> TransformTrack {
        try TransformTrack(
            property: property.model,
            keyframes: try keyframes.map { try $0.model() }
        )
    }
}

public struct AnimationPatch: Codable, Sendable {
    public let tracks: [TransformTrackPatch]

    public init(tracks: [TransformTrackPatch]) {
        self.tracks = tracks
    }

    public func model() throws -> ClipAnimation {
        try ClipAnimation(tracks: try tracks.map { try $0.model() })
    }
}

public struct TransitionPatch: Codable, Sendable {
    public let kind: ToolTransitionKind
    public let duration: RationalTime

    public init(kind: ToolTransitionKind, duration: RationalTime) {
        self.kind = kind
        self.duration = duration
    }

    func model() throws -> Transition {
        try Transition(kind: kind.model, duration: duration)
    }
}

public struct LUTPatch: Codable, Sendable {
    public let path: String
    public let gridSize: Int
    public let strength: Double?

    public init(path: String, gridSize: Int, strength: Double? = nil) {
        self.path = path
        self.gridSize = gridSize
        self.strength = strength
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case gridSize = "grid_size"
        case strength
    }

    func model() throws -> ClipLUT {
        try ClipLUT(
            path: path,
            gridSize: gridSize,
            strength: strength ?? 1
        )
    }
}

public struct ColorRGBPatch: Codable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    func model() throws -> ClipColorRGB {
        try ClipColorRGB(red: red, green: green, blue: blue)
    }
}

public struct ChromaKeyPatch: Codable, Sendable {
    public let keyColor: ColorRGBPatch?
    public let tolerance: Double?
    public let softness: Double?
    public let spill: Double?

    public init(
        keyColor: ColorRGBPatch? = nil,
        tolerance: Double? = nil,
        softness: Double? = nil,
        spill: Double? = nil
    ) {
        self.keyColor = keyColor
        self.tolerance = tolerance
        self.softness = softness
        self.spill = spill
    }

    private enum CodingKeys: String, CodingKey {
        case keyColor = "key_color"
        case tolerance
        case softness
        case spill
    }

    func model() throws -> ClipChromaKey {
        try ClipChromaKey(
            keyColor: try keyColor?.model() ?? .green,
            tolerance: tolerance ?? 0.2,
            softness: softness ?? 0.1,
            spill: spill ?? 0.5
        )
    }
}
