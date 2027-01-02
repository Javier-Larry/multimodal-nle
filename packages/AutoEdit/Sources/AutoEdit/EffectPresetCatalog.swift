import Foundation
import TimelineCore

/// Compact builder input for a built-in effect; ids are derived from the
/// preset id and position so built-ins stay byte-stable across launches.
struct EffectSpec {
    let kind: ClipEffect.Kind
    let amount: Double
    var intensity: Double = 1
    var angle: Double = 45
    var seed: Int = 1
}

/// Built-in presets covering all nine `ClipEffect.Kind` cases. Every value
/// sits inside the same bounds `ClipEffect.init` enforces, so construction
/// only fails if a constant drifts outside its kind's range.
enum EffectPresetCatalog {
    static let builtIn: [EffectPreset] = [
        preset("cinematic", "电影感", .cinematic, [
            EffectSpec(kind: .vignette, amount: 0.36),
            EffectSpec(kind: .grain, amount: 0.16, seed: 7),
            EffectSpec(kind: .sharpen, amount: 0.45),
            EffectSpec(kind: .chromaticAberration, amount: 2.0)
        ]),
        preset("retro", "复古胶片", .retro, [
            EffectSpec(kind: .grain, amount: 0.35, seed: 11),
            EffectSpec(kind: .halftone, amount: 8.0, angle: 30),
            EffectSpec(kind: .vignette, amount: 0.30),
            EffectSpec(kind: .chromaticAberration, amount: 3.0)
        ]),
        preset("neon", "霓虹", .neon, [
            EffectSpec(kind: .glow, amount: 14.0, intensity: 1.5),
            EffectSpec(kind: .chromaticAberration, amount: 6.0),
            EffectSpec(kind: .vignette, amount: 0.22)
        ]),
        preset("noir", "黑白胶片", .monochrome, [
            EffectSpec(kind: .grain, amount: 0.22, seed: 3),
            EffectSpec(kind: .sharpen, amount: 0.8),
            EffectSpec(kind: .vignette, amount: 0.34),
            EffectSpec(kind: .edgeDetect, amount: 0.18)
        ]),
        preset("softGlow", "柔光", .soft, [
            EffectSpec(kind: .blur, amount: 1.5),
            EffectSpec(kind: .glow, amount: 10.0, intensity: 1.3),
            EffectSpec(kind: .grain, amount: 0.05, seed: 5),
            EffectSpec(kind: .chromaticAberration, amount: 0.8)
        ]),
        preset("pixelArt", "像素风", .stylized, [
            EffectSpec(kind: .pixelate, amount: 14.0),
            EffectSpec(kind: .sharpen, amount: 0.3),
            EffectSpec(kind: .grain, amount: 0.06, seed: 9)
        ]),
        preset("comic", "漫画半色调", .stylized, [
            EffectSpec(kind: .halftone, amount: 6.0, intensity: 1.1, angle: 45),
            EffectSpec(kind: .edgeDetect, amount: 0.35),
            EffectSpec(kind: .sharpen, amount: 0.4),
            EffectSpec(kind: .grain, amount: 0.05, seed: 13)
        ]),
        preset("lineArt", "线稿", .stylized, [
            EffectSpec(kind: .edgeDetect, amount: 0.9),
            EffectSpec(kind: .sharpen, amount: 0.6),
            EffectSpec(kind: .grain, amount: 0.04, seed: 17),
            EffectSpec(kind: .vignette, amount: 0.15)
        ]),
        preset("dreamy", "朦胧梦境", .soft, [
            EffectSpec(kind: .blur, amount: 4.0),
            EffectSpec(kind: .glow, amount: 18.0, intensity: 1.6),
            EffectSpec(kind: .grain, amount: 0.08, seed: 19),
            EffectSpec(kind: .chromaticAberration, amount: 1.5)
        ])
    ]

    static func preset(
        _ id: String,
        _ name: String,
        _ category: EffectPresetCategory,
        _ specs: [EffectSpec]
    ) -> EffectPreset {
        let effects = specs.enumerated().compactMap { index, spec in
            try? ClipEffect(
                id: effectID(presetID: id, index: index),
                kind: spec.kind,
                amount: spec.amount,
                intensity: spec.intensity,
                angle: spec.angle,
                seed: spec.seed
            )
        }
        return EffectPreset(id: id, name: name, category: category, effects: effects)
    }

    /// Stable UUID derived from the preset id and effect position, so tests
    /// and saved projects can compare presets without random identifiers.
    static func effectID(presetID: String, index: Int) -> UUID {
        let key = "\(presetID)#\(index)"
        let high = fnv1a(key, seed: 0xcbf2_9ce4_8422_2325)
        let low = fnv1a(key + "#b", seed: 0x8422_2325_cbf2_9ce4)
        let combined = hex(high) + hex(low)
        let group1 = String(combined.prefix(8))
        let rest = combined.dropFirst(8)
        let group2 = String(rest.prefix(4))
        let rest2 = rest.dropFirst(4)
        let group3 = String(rest2.prefix(4))
        let rest3 = rest2.dropFirst(4)
        let group4 = String(rest3.prefix(4))
        let group5 = String(rest3.dropFirst(4))
        let formatted = group1 + "-" + group2 + "-" + group3 + "-" + group4 + "-" + group5
        return UUID(uuidString: formatted) ?? UUID()
    }

    private static func fnv1a(_ value: String, seed: UInt64) -> UInt64 {
        var hash = seed
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x1_0000_0001_b3
        }
        return hash
    }

    private static func hex(_ value: UInt64) -> String {
        let raw = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 16 - raw.count)) + raw
    }
}
