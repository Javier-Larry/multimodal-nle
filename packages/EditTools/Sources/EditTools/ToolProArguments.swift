// swiftlint:disable identifier_name inclusive_language
import Foundation
import TimelineCore

public struct ColorCurvePointPatch: Codable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    func model() throws -> ColorCurvePoint {
        try ColorCurvePoint(x: x, y: y)
    }
}

/// Patch form of RGB curves. Omitted channels keep the clip's existing curve;
/// an explicit empty array clears that channel.
public struct ColorCurvesPatch: Codable, Sendable {
    public let master: [ColorCurvePointPatch]?
    public let red: [ColorCurvePointPatch]?
    public let green: [ColorCurvePointPatch]?
    public let blue: [ColorCurvePointPatch]?

    public init(
        master: [ColorCurvePointPatch]? = nil,
        red: [ColorCurvePointPatch]? = nil,
        green: [ColorCurvePointPatch]? = nil,
        blue: [ColorCurvePointPatch]? = nil
    ) {
        self.master = master
        self.red = red
        self.green = green
        self.blue = blue
    }

    public func applying(to existing: ClipColorCurves?) throws -> ClipColorCurves {
        let base = existing ?? .identity
        func merged(
            _ patch: [ColorCurvePointPatch]?,
            _ current: [ColorCurvePoint]
        ) throws -> [ColorCurvePoint] {
            guard let patch else { return current }
            return try patch.map { try $0.model() }
        }
        return try ClipColorCurves(
            master: try merged(master, base.master),
            red: try merged(red, base.red),
            green: try merged(green, base.green),
            blue: try merged(blue, base.blue)
        )
    }
}

public struct SetClipColorCurvesArgs: Codable, Sendable {
    public let clipID: ClipID
    public let curves: ColorCurvesPatch

    public init(clipID: ClipID, curves: ColorCurvesPatch) {
        self.clipID = clipID
        self.curves = curves
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case curves
    }
}

public struct MaskKeyframePatch: Codable, Sendable {
    public let time: RationalTime
    public let points: [MaskPointPatch]
    public let easing: ToolEasing?

    public init(
        time: RationalTime,
        points: [MaskPointPatch],
        easing: ToolEasing? = nil
    ) {
        self.time = time
        self.points = points
        self.easing = easing
    }

    func model() throws -> MaskKeyframe {
        try MaskKeyframe(
            time: time,
            points: try points.map { try $0.model() },
            easing: easing?.model ?? .linear
        )
    }
}

public struct SetClipMaskKeyframesArgs: Codable, Sendable {
    public let clipID: ClipID
    public let maskID: MaskID
    public let keyframes: [MaskKeyframePatch]

    public init(
        clipID: ClipID,
        maskID: MaskID,
        keyframes: [MaskKeyframePatch]
    ) {
        self.clipID = clipID
        self.maskID = maskID
        self.keyframes = keyframes
    }

    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case maskID = "mask_id"
        case keyframes
    }
}

public struct SecondaryGradePatch: Codable, Sendable {
    public let hueCenter: Double
    public let hueWidth: Double
    public let softness: Double?
    public let saturationLow: Double?
    public let saturationHigh: Double?
    public let luminanceLow: Double?
    public let luminanceHigh: Double?
    public let invert: Bool?
    public let grade: ColorPatch?

    public init(
        hueCenter: Double,
        hueWidth: Double,
        softness: Double? = nil,
        saturationLow: Double? = nil,
        saturationHigh: Double? = nil,
        luminanceLow: Double? = nil,
        luminanceHigh: Double? = nil,
        invert: Bool? = nil,
        grade: ColorPatch? = nil
    ) {
        self.hueCenter = hueCenter
        self.hueWidth = hueWidth
        self.softness = softness
        self.saturationLow = saturationLow
        self.saturationHigh = saturationHigh
        self.luminanceLow = luminanceLow
        self.luminanceHigh = luminanceHigh
        self.invert = invert
        self.grade = grade
    }

    private enum CodingKeys: String, CodingKey {
        case hueCenter = "hue_center"
        case hueWidth = "hue_width"
        case softness
        case saturationLow = "saturation_low"
        case saturationHigh = "saturation_high"
        case luminanceLow = "luminance_low"
        case luminanceHigh = "luminance_high"
        case invert
        case grade
    }

    func model() throws -> ClipSecondaryGrade {
        let gradeModel = try (grade ?? ColorPatch()).applying(to: .identity)
        return try ClipSecondaryGrade(
            hueCenter: hueCenter,
            hueWidth: hueWidth,
            softness: softness ?? 0.05,
            saturationLow: saturationLow ?? 0,
            saturationHigh: saturationHigh ?? 1,
            luminanceLow: luminanceLow ?? 0,
            luminanceHigh: luminanceHigh ?? 1,
            invert: invert ?? false,
            grade: gradeModel
        )
    }
}

public struct SetClipSecondaryGradeArgs: Sendable {
    public let clipID: ClipID
    public let secondaryGrade: SecondaryGradePatch?

    public init(clipID: ClipID, secondaryGrade: SecondaryGradePatch?) {
        self.clipID = clipID
        self.secondaryGrade = secondaryGrade
    }
}

extension SetClipSecondaryGradeArgs: Decodable {
    private enum CodingKeys: String, CodingKey {
        case clipID = "clip_id"
        case secondaryGrade = "secondary_grade"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.clipID = try container.decode(ClipID.self, forKey: .clipID)
        guard container.contains(.secondaryGrade) else {
            throw DecodingError.keyNotFound(
                CodingKeys.secondaryGrade,
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "secondary_grade is required; use null to clear"
                )
            )
        }
        self.secondaryGrade = try container.decodeIfPresent(
            SecondaryGradePatch.self,
            forKey: .secondaryGrade
        )
    }
}

// swiftlint:enable identifier_name inclusive_language
