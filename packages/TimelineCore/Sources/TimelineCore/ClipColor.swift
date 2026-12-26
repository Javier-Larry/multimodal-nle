/// A linear color grade applied to a clip before it is blended.
///
/// The values are neutral at zero (and saturation at one), so a clip without a
/// grade encodes no color object and reads exactly like a pre-M6 document.
public struct ClipColorGrade: Hashable, Sendable, Codable {
    public let exposure: Double
    public let contrast: Double
    public let saturation: Double
    public let temperature: Double
    public let tint: Double
    public let lift: ColorGradeRGB
    public let gamma: ColorGradeRGB
    public let gain: ColorGradeRGB
    public let curves: ClipColorCurves?

    public static let identity = ClipColorGrade(
        uncheckedExposure: 0,
        contrast: 0,
        saturation: 1,
        temperature: 0,
        tint: 0,
        lift: .zero,
        gamma: .one,
        gain: .one,
        curves: nil
    )

    public init(
        exposure: Double = 0,
        contrast: Double = 0,
        saturation: Double = 1,
        temperature: Double = 0,
        tint: Double = 0,
        lift: ColorGradeRGB = .zero,
        gamma: ColorGradeRGB = .one,
        gain: ColorGradeRGB = .one,
        curves: ClipColorCurves? = nil
    ) throws(TimelineModelError) {
        guard
            exposure.isFinite, (-4...4).contains(exposure),
            contrast.isFinite, (-1...1).contains(contrast),
            saturation.isFinite, (0...2).contains(saturation),
            temperature.isFinite, (-1...1).contains(temperature),
            tint.isFinite, (-1...1).contains(tint),
            Self.isBounded(lift, in: -1...1),
            Self.isBounded(gamma, in: 0.2...4),
            Self.isBounded(gain, in: 0...4)
        else {
            throw .invalidColor
        }
        self.init(
            uncheckedExposure: exposure,
            contrast: contrast,
            saturation: saturation,
            temperature: temperature,
            tint: tint,
            lift: lift,
            gamma: gamma,
            gain: gain,
            curves: (curves?.isIdentity ?? true) ? nil : curves
        )
    }

    private static func isBounded(
        _ color: ColorGradeRGB,
        in range: ClosedRange<Double>
    ) -> Bool {
        range.contains(color.red)
            && range.contains(color.green)
            && range.contains(color.blue)
    }

    private init(
        uncheckedExposure exposure: Double,
        contrast: Double,
        saturation: Double,
        temperature: Double,
        tint: Double,
        lift: ColorGradeRGB,
        gamma: ColorGradeRGB,
        gain: ColorGradeRGB,
        curves: ClipColorCurves?
    ) {
        self.exposure = exposure
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.tint = tint
        self.lift = lift
        self.gamma = gamma
        self.gain = gain
        self.curves = curves
    }

    public var isIdentity: Bool { self == .identity }

    private enum CodingKeys: String, CodingKey {
        case exposure
        case contrast
        case saturation
        case temperature
        case tint
        case lift
        case gamma
        case gain
        case curves
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                exposure: container.decodeIfPresent(
                    Double.self,
                    forKey: .exposure
                ) ?? 0,
                contrast: container.decodeIfPresent(
                    Double.self,
                    forKey: .contrast
                ) ?? 0,
                saturation: container.decodeIfPresent(
                    Double.self,
                    forKey: .saturation
                ) ?? 1,
                temperature: container.decodeIfPresent(
                    Double.self,
                    forKey: .temperature
                ) ?? 0,
                tint: container.decodeIfPresent(Double.self, forKey: .tint) ?? 0,
                lift: container.decodeIfPresent(
                    ColorGradeRGB.self,
                    forKey: .lift
                ) ?? .zero,
                gamma: container.decodeIfPresent(
                    ColorGradeRGB.self,
                    forKey: .gamma
                ) ?? .one,
                gain: container.decodeIfPresent(
                    ColorGradeRGB.self,
                    forKey: .gain
                ) ?? .one,
                curves: container.decodeIfPresent(
                    ClipColorCurves.self,
                    forKey: .curves
                )
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .exposure,
                in: container,
                debugDescription: "Invalid color grade: \(error)"
            )
        }
    }

    /// Neutral fields are omitted so a small grade stays a small JSON object.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if exposure != 0 {
            try container.encode(exposure, forKey: .exposure)
        }
        if contrast != 0 {
            try container.encode(contrast, forKey: .contrast)
        }
        if saturation != 1 {
            try container.encode(saturation, forKey: .saturation)
        }
        if temperature != 0 {
            try container.encode(temperature, forKey: .temperature)
        }
        if tint != 0 {
            try container.encode(tint, forKey: .tint)
        }
        if !lift.isZero {
            try container.encode(lift, forKey: .lift)
        }
        if !gamma.isOne {
            try container.encode(gamma, forKey: .gamma)
        }
        if !gain.isOne {
            try container.encode(gain, forKey: .gain)
        }
        if let curves, !curves.isIdentity {
            try container.encode(curves, forKey: .curves)
        }
    }
}

/// A reference to a `.cube` 3D LUT on disk.
///
/// L1 stores only the path, grid size, and mix strength. L2 owns the file
/// format parser and refuses oversized files; the model keeps the reference
/// small and JSON-friendly. The path is absolute for now because LUT files
/// are not part of the media asset registry yet.
public struct ClipLUT: Hashable, Sendable, Codable {
    public let path: String
    public let gridSize: Int
    public let strength: Double

    public init(
        path: String,
        gridSize: Int,
        strength: Double = 1
    ) throws(TimelineModelError) {
        guard
            !path.isEmpty,
            path.count <= 4096,
            !path.contains("\0"),
            (2...64).contains(gridSize),
            strength.isFinite,
            (0...1).contains(strength)
        else {
            throw .invalidLUT
        }
        self.path = path
        self.gridSize = gridSize
        self.strength = strength
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case gridSize
        case strength
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        do {
            try self.init(
                path: container.decode(String.self, forKey: .path),
                gridSize: container.decode(Int.self, forKey: .gridSize),
                strength: container.decodeIfPresent(
                    Double.self,
                    forKey: .strength
                ) ?? 1
            )
        } catch {
            throw DecodingError.dataCorruptedError(
                forKey: .path,
                in: container,
                debugDescription: "Invalid LUT reference: \(error)"
            )
        }
    }
}
