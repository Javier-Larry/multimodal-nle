import EditTools
import Foundation
import RenderPipeline
import TimelineCore

/// Request for a style-driven 3D text clip. `style` is free-form Chinese or
/// English keywords; the director maps them deterministically to a material,
/// camera move, and preset geometry without calling any model.
public struct Text3DRequest: Codable, Hashable, Sendable {
    public let text: String
    public let style: String
    public let durationSeconds: Double
    public let width: Int
    public let height: Int
    public let fps: Double
    public let transparentBackground: Bool
    public let backgroundColor: Text3DColor?
    public let accent: Text3DColor?
    public let fontName: String?
    public let material: Text3DMaterialPreset?
    public let cameraMove: Text3DCameraMove?
    public let extrusionDepth: Double?
    public let chamferRadius: Double?
    public let glowIntensity: Double?

    public init(
        text: String,
        style: String = "",
        durationSeconds: Double,
        width: Int = 1920,
        height: Int = 1080,
        fps: Double = 30,
        transparentBackground: Bool = true,
        backgroundColor: Text3DColor? = nil,
        accent: Text3DColor? = nil,
        fontName: String? = nil,
        material: Text3DMaterialPreset? = nil,
        cameraMove: Text3DCameraMove? = nil,
        extrusionDepth: Double? = nil,
        chamferRadius: Double? = nil,
        glowIntensity: Double? = nil
    ) {
        self.text = text
        self.style = style
        self.durationSeconds = durationSeconds
        self.width = width
        self.height = height
        self.fps = fps
        self.transparentBackground = transparentBackground
        self.backgroundColor = backgroundColor
        self.accent = accent
        self.fontName = fontName
        self.material = material
        self.cameraMove = cameraMove
        self.extrusionDepth = extrusionDepth
        self.chamferRadius = chamferRadius
        self.glowIntensity = glowIntensity
    }
}

/// A rendered 3D text spec plus the style decisions that produced it.
public struct Text3DDirection: Codable, Hashable, Sendable {
    public let spec: Text3DSpec
    public let presetName: String
    public let matchedKeywords: [String]
    public let summary: String

    public init(
        spec: Text3DSpec,
        presetName: String,
        matchedKeywords: [String],
        summary: String
    ) {
        self.spec = spec
        self.presetName = presetName
        self.matchedKeywords = matchedKeywords
        self.summary = summary
    }
}

/// Turns a style description into a deterministic 3D text preset. The same
/// request always produces the same spec and keywords.
public struct Text3DDirector: Sendable {
    public init() {}

    private struct Preset {
        let extrusionDepth: Double
        let chamferRadius: Double
        let glowIntensity: Double
        let accent: Text3DColor
    }

    private struct KeywordRule<Value: Sendable>: Sendable {
        let value: Value
        let keywords: [String]
    }

    private static let materialRules: [KeywordRule<Text3DMaterialPreset>] = [
        KeywordRule(
            value: .neon,
            keywords: ["霓虹", "赛博", "科技", "未来", "荧光", "neon", "cyber", "tech", "futur"]
        ),
        KeywordRule(
            value: .chrome,
            keywords: ["铬", "银", "金属", "镜面", "钢铁", "chrome", "silver", "metal"]
        ),
        KeywordRule(
            value: .gold,
            keywords: ["金", "奢华", "高端", "尊贵", "黑金", "黄金", "gold", "luxur"]
        ),
        KeywordRule(
            value: .glass,
            keywords: ["玻璃", "水晶", "透明", "冰", "晶莹", "glass", "crystal", "ice"]
        ),
        KeywordRule(
            value: .metal,
            keywords: ["拉丝", "钛", "机械", "工业", "硬核", "金属", "titanium"]
        ),
        KeywordRule(
            value: .matte,
            keywords: ["极简", "简约", "哑光", "白", "素雅", "matte", "minimal", "white"]
        )
    ]

    private static let cameraRules: [KeywordRule<Text3DCameraMove>] = [
        KeywordRule(
            value: .orbit,
            keywords: ["环绕", "旋转", "转台", "orbit"]
        ),
        KeywordRule(
            value: .pushIn,
            keywords: ["推进", "推近", "推镜", "push", "zoom"]
        ),
        KeywordRule(
            value: .pullOut,
            keywords: ["拉远", "后拉", "pull", "远景"]
        ),
        KeywordRule(
            value: .tilt,
            keywords: ["上摇", "下摇", "摇移", "摇镜", "扫过", "tilt"]
        ),
        KeywordRule(
            value: .dramatic,
            keywords: ["斜", "动感", "冲击", "炸", "dramatic", "倾斜"]
        )
    ]

    private static let pinkKeywords = ["粉", "桃", "pink", "rose", "magenta"]

    public func direct(_ request: Text3DRequest) throws(Text3DError) -> Text3DDirection {
        let style = request.style.lowercased()
        let materialChoice = Self.choice(
            explicit: request.material,
            rules: Self.materialRules,
            fallback: .chrome,
            style: style
        )
        let cameraChoice = Self.choice(
            explicit: request.cameraMove,
            rules: Self.cameraRules,
            fallback: .orbit,
            style: style
        )
        let preset = Self.preset(for: materialChoice.value, style: style)
        let spec = try Self.makeSpec(
            request,
            material: materialChoice.value,
            cameraMove: cameraChoice.value,
            preset: preset
        )
        return Text3DDirection(
            spec: spec,
            presetName: materialChoice.value.rawValue,
            matchedKeywords: materialChoice.matched + cameraChoice.matched,
            summary: Self.summary(for: spec)
        )
    }

    private static func choice<Value>(
        explicit: Value?,
        rules: [KeywordRule<Value>],
        fallback: Value,
        style: String
    ) -> (value: Value, matched: [String]) {
        if let explicit {
            return (explicit, [])
        }
        if let best = bestRule(in: rules, style: style) {
            return (best.value, best.matched)
        }
        return (fallback, [])
    }

    private static func makeSpec(
        _ request: Text3DRequest,
        material: Text3DMaterialPreset,
        cameraMove: Text3DCameraMove,
        preset: Preset
    ) throws(Text3DError) -> Text3DSpec {
        guard let duration = EditTime.time(
            seconds: request.durationSeconds,
            denominator: 1000
        ), duration > .zero,
            let frameRate = EditTime.time(
                seconds: request.fps,
                denominator: 1000
            ), frameRate > .zero
        else {
            throw .invalidSpec
        }
        do {
            return try Text3DSpec(
                text: request.text,
                fontName: request.fontName,
                material: material,
                cameraMove: cameraMove,
                accent: request.accent ?? preset.accent,
                duration: duration,
                extrusionDepth: request.extrusionDepth ?? preset.extrusionDepth,
                chamferRadius: request.chamferRadius ?? preset.chamferRadius,
                glowIntensity: request.glowIntensity ?? preset.glowIntensity,
                transparentBackground: request.transparentBackground,
                backgroundColor: request.backgroundColor ?? .black,
                width: request.width,
                height: request.height,
                frameRate: frameRate
            )
        } catch {
            throw .invalidSpec
        }
    }

    private static func summary(for spec: Text3DSpec) -> String {
        let durationSeconds = Double(spec.duration.num) / Double(spec.duration.den)
        let fps = Double(spec.frameRate.num) / Double(spec.frameRate.den)
        let backgroundText = spec.transparentBackground ? "透明背景" : "纯色背景"
        return "\(spec.material.displayName) · \(spec.cameraMove.displayName) · "
            + "\(backgroundText) · \(String(format: "%.1f", durationSeconds))s @ "
            + "\(String(format: "%.0f", fps))fps"
    }

    private static func bestRule<Value>(
        in rules: [KeywordRule<Value>],
        style: String
    ) -> (value: Value, matched: [String])? {
        var best: (value: Value, matched: [String])?
        for rule in rules {
            let hits = rule.keywords.filter { style.contains($0) }
            guard !hits.isEmpty else { continue }
            if hits.count > (best?.matched.count ?? 0) {
                best = (rule.value, hits)
            }
        }
        return best
    }

    private static func preset(
        for material: Text3DMaterialPreset,
        style: String
    ) -> Preset {
        switch material {
        case .chrome:
            return Preset(
                extrusionDepth: 0.22,
                chamferRadius: 0.035,
                glowIntensity: 0.8,
                accent: .steel
            )
        case .gold:
            return Preset(
                extrusionDepth: 0.28,
                chamferRadius: 0.05,
                glowIntensity: 1.0,
                accent: .gold
            )
        case .metal:
            return Preset(
                extrusionDepth: 0.24,
                chamferRadius: 0.025,
                glowIntensity: 0.5,
                accent: .steel
            )
        case .glass:
            return Preset(
                extrusionDepth: 0.2,
                chamferRadius: 0.06,
                glowIntensity: 0.4,
                accent: .iceBlue
            )
        case .neon:
            let pink = pinkKeywords.contains { style.contains($0) }
            return Preset(
                extrusionDepth: 0.16,
                chamferRadius: 0.03,
                glowIntensity: 1.6,
                accent: pink ? .pink : .cyan
            )
        case .matte:
            return Preset(
                extrusionDepth: 0.14,
                chamferRadius: 0.02,
                glowIntensity: 0,
                accent: .warmWhite
            )
        }
    }
}
