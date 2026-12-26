import Foundation
import TimelineCore

public enum Text3DError: Error, Equatable, Sendable {
    case invalidSpec
    case rendererUnavailable
    case renderFailed
    case cannotWrite
    case writerFailed
}

public enum Text3DMaterialPreset: String, CaseIterable, Codable, Hashable, Sendable {
    case chrome
    case gold
    case metal
    case glass
    case neon
    case matte

    public var displayName: String {
        switch self {
        case .chrome: "镜面铬"
        case .gold: "奢华金"
        case .metal: "拉丝金属"
        case .glass: "通透玻璃"
        case .neon: "霓虹发光"
        case .matte: "极简哑光"
        }
    }
}

public enum Text3DCameraMove: String, CaseIterable, Codable, Hashable, Sendable {
    case pushIn
    case pullOut
    case orbit
    case tilt
    case dramatic

    public var displayName: String {
        switch self {
        case .pushIn: "镜头推进"
        case .pullOut: "镜头拉远"
        case .orbit: "环绕展示"
        case .tilt: "上下摇移"
        case .dramatic: "斜角动感"
        }
    }
}

/// Linear RGBA in 0...1. Kept independent of AppKit so the spec is pure data.
public struct Text3DColor: Codable, Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") {
            text.removeFirst()
        }
        guard text.count == 6 || text.count == 8,
              let value = UInt32(text, radix: 16)
        else {
            return nil
        }
        let hasAlpha = text.count == 8
        self.red = Double((value >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
        self.green = Double((value >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
        self.blue = Double((value >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
        self.alpha = hasAlpha ? Double(value & 0xFF) / 255 : 1
    }

    public var hexString: String {
        let redByte = Int((red * 255).rounded())
        let greenByte = Int((green * 255).rounded())
        let blueByte = Int((blue * 255).rounded())
        let alphaByte = Int((alpha * 255).rounded())
        return String(format: "#%02X%02X%02X%02X", redByte, greenByte, blueByte, alphaByte)
    }

    public static let white = Text3DColor(red: 1, green: 1, blue: 1)
    public static let black = Text3DColor(red: 0, green: 0, blue: 0)
    public static let cyan = Text3DColor(red: 0.05, green: 0.9, blue: 1)
    public static let pink = Text3DColor(red: 1, green: 0.24, blue: 0.72)
    public static let gold = Text3DColor(red: 1, green: 0.78, blue: 0.34)
    public static let iceBlue = Text3DColor(red: 0.55, green: 0.82, blue: 1)
    public static let steel = Text3DColor(red: 0.62, green: 0.7, blue: 0.82)
    public static let warmWhite = Text3DColor(red: 1, green: 0.94, blue: 0.84)

    var isValid: Bool {
        [red, green, blue, alpha].allSatisfy { $0.isFinite && (0...1).contains($0) }
    }
}

/// Pure-data description of a deterministic 3D text clip. The renderer draws
/// it into a normal ProRes 4444 `.mov` asset (transparent by default), so it
/// can be overlaid on any existing timeline without changing the L1 model.
public struct Text3DSpec: Codable, Hashable, Sendable {
    public let text: String
    public let fontName: String?
    public let material: Text3DMaterialPreset
    public let cameraMove: Text3DCameraMove
    public let accent: Text3DColor
    public let extrusionDepth: Double
    public let chamferRadius: Double
    public let glowIntensity: Double
    public let transparentBackground: Bool
    public let backgroundColor: Text3DColor
    public let duration: RationalTime
    public let width: Int
    public let height: Int
    public let frameRate: RationalTime

    public init(
        text: String,
        fontName: String? = nil,
        material: Text3DMaterialPreset = .chrome,
        cameraMove: Text3DCameraMove = .orbit,
        accent: Text3DColor = .cyan,
        duration: RationalTime,
        extrusionDepth: Double = 0.22,
        chamferRadius: Double = 0.035,
        glowIntensity: Double = 1.0,
        transparentBackground: Bool = true,
        backgroundColor: Text3DColor = .black,
        width: Int = 1920,
        height: Int = 1080,
        frameRate: RationalTime = (try? RationalTime(num: 30, den: 1)) ?? .zero
    ) throws(Text3DError) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false)
        let hasControl = trimmed.unicodeScalars.contains { scalar in
            scalar.value < 32 && scalar.value != 10
        }
        let seconds = Double(duration.num) / Double(duration.den)
        let fps = Double(frameRate.num) / Double(frameRate.den)
        guard !trimmed.isEmpty,
              trimmed.count <= 80,
              lines.count <= 4,
              lines.allSatisfy({ $0.count <= 32 }),
              !hasControl,
              duration > .zero,
              seconds <= 120,
              width >= 64, width <= 4096,
              height >= 64, height <= 4096,
              width % 2 == 0, height % 2 == 0,
              frameRate > .zero,
              fps >= 1, fps <= 120,
              extrusionDepth.isFinite, extrusionDepth >= 0.02, extrusionDepth <= 1.0,
              chamferRadius.isFinite, chamferRadius >= 0, chamferRadius <= 0.25,
              glowIntensity.isFinite, glowIntensity >= 0, glowIntensity <= 3,
              accent.isValid,
              backgroundColor.isValid
        else {
            throw .invalidSpec
        }
        if let fontName {
            guard !fontName.isEmpty,
                  fontName.count <= 64,
                  !fontName.contains("\n")
            else {
                throw .invalidSpec
            }
        }
        self.text = trimmed
        self.fontName = fontName
        self.material = material
        self.cameraMove = cameraMove
        self.accent = accent
        self.extrusionDepth = extrusionDepth
        self.chamferRadius = chamferRadius
        self.glowIntensity = glowIntensity
        self.transparentBackground = transparentBackground
        self.backgroundColor = backgroundColor
        self.duration = duration
        self.width = width
        self.height = height
        self.frameRate = frameRate
    }

    public var frameCount: Int {
        let seconds = Double(duration.num) / Double(duration.den)
        let fps = Double(frameRate.num) / Double(frameRate.den)
        return max(1, Int((seconds * fps).rounded()))
    }

    public var lineCount: Int {
        text.split(separator: "\n", omittingEmptySubsequences: false).count
    }
}
