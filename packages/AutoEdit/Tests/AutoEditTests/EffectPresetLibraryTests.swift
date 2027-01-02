import Foundation
import Testing
import TimelineCore
@testable import AutoEdit

@Suite("Effect preset library")
struct EffectPresetLibraryTests {
    private func assertBounded(_ effects: [ClipEffect], source: String) {
        #expect(effects.count <= EffectPreset.maxEffects, "\(source) exceeds max effects")
        for effect in effects {
            #expect(effect.isValid, "\(source) has an invalid \(effect.kind.rawValue) effect")
            #expect(effect.kind.amountRange.contains(effect.amount), "\(source) amount out of range")
            #expect((0...4).contains(effect.intensity), "\(source) intensity out of range")
            #expect((0...360).contains(effect.angle), "\(source) angle out of range")
            #expect((0...100_000).contains(effect.seed), "\(source) seed out of range")
        }
    }

    @Test("built-in presets are unique, non-empty and bounded")
    func builtInsAreBounded() {
        let presets = EffectPresetLibrary.all()
        #expect(!presets.isEmpty)
        #expect(presets.count == 9)
        #expect(Set(presets.map(\.id)).count == presets.count)
        #expect(Set(presets.map(\.name)).count == presets.count)
        #expect(Set(presets).count == presets.count)
        #expect(presets.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty })
        for preset in presets {
            #expect(!preset.effects.isEmpty, "\(preset.id) should have effects")
            assertBounded(preset.effects, source: preset.id)
            #expect(Set(preset.effects.map(\.id)).count == preset.effects.count)
        }
        let allEffectIDs = presets.flatMap { $0.effects.map(\.id) }
        #expect(Set(allEffectIDs).count == allEffectIDs.count)
        #expect(EffectPresetLibrary.builtIn == presets)
    }

    @Test("built-in presets cover all nine effect kinds and every category")
    func catalogCoverage() {
        let kinds = Set(EffectPresetLibrary.all().flatMap { $0.effects.map(\.kind) })
        #expect(kinds == Set(ClipEffect.Kind.allCases))
        #expect(Set(ClipEffect.Kind.allCases).count == 9)
        for category in EffectPresetCategory.allCases {
            let presets = EffectPresetLibrary.category(category)
            #expect(!presets.isEmpty, "category \(category.rawValue) should have presets")
            #expect(presets.allSatisfy { $0.category == category })
            #expect(!category.displayName.isEmpty)
        }
        #expect(EffectPresetLibrary.category(.neon).map(\.id) == ["neon"])
        #expect(Set(EffectPresetLibrary.category(.soft).map(\.id)) == ["softGlow", "dreamy"])
        #expect(
            EffectPresetLibrary.all().reduce(0) { $0 + $1.effects.count }
                == EffectPresetLibrary.all().flatMap(\.effects).count
        )
    }

    @Test("default preset and id lookup")
    func defaultAndLookup() {
        #expect(EffectPresetLibrary.defaultPresetID == "cinematic")
        #expect(EffectPresetLibrary.defaultPreset.id == "cinematic")
        #expect(EffectPresetLibrary.preset(id: "neon")?.name == "霓虹")
        #expect(EffectPresetLibrary.preset(id: "  CINEMATIC ")?.id == "cinematic")
        #expect(EffectPresetLibrary.preset(id: "missing") == nil)
        #expect(EffectPresetLibrary.preset(id: "   ") == nil)
        #expect(EffectPresetLibrary.apply(id: "missing") == EffectPresetLibrary.defaultPreset.effects)
    }

    @Test("search matches names, categories and effect kinds case-insensitively")
    func search() {
        let all = EffectPresetLibrary.all()
        #expect(EffectPresetLibrary.search("") == all)
        #expect(EffectPresetLibrary.search("   ") == all)
        #expect(EffectPresetLibrary.search("霓虹").map(\.id) == ["neon"])
        #expect(EffectPresetLibrary.search("NEON").map(\.id) == ["neon"])
        #expect(EffectPresetLibrary.search("电影").map(\.id) == ["cinematic"])
        #expect(EffectPresetLibrary.search("cinematic").map(\.id) == ["cinematic"])
        #expect(EffectPresetLibrary.search("黑白").map(\.id) == ["noir"])
        #expect(EffectPresetLibrary.search("柔光").map(\.id) == ["softGlow", "dreamy"])
        #expect(EffectPresetLibrary.search("胶片").map(\.id) == ["retro", "noir"])
        #expect(
            Set(EffectPresetLibrary.search("glow").map(\.id))
                == ["neon", "softGlow", "dreamy"]
        )
        #expect(
            Set(EffectPresetLibrary.search("vignette").map(\.id))
                == ["cinematic", "retro", "neon", "noir", "lineArt"]
        )
        #expect(EffectPresetLibrary.search("edge_detect").map(\.id) == ["noir", "comic", "lineArt"])
        #expect(EffectPresetLibrary.search("stylized").map(\.id) == ["pixelArt", "comic", "lineArt"])
        #expect(EffectPresetLibrary.search("不存在的预设").isEmpty)
    }

    @Test("apply returns a copy of the preset effects by default")
    func applyWithoutOverrides() {
        let neon = EffectPresetLibrary.preset(id: "neon")
        #expect(neon != nil)
        guard let neon else { return }
        let applied = EffectPresetLibrary.apply(neon)
        #expect(applied == neon.effects)
        #expect(applied.count <= EffectPreset.maxEffects)
        assertBounded(applied, source: "neon")
    }

    @Test("overrides change only matching effects and clamp to legal bounds")
    func applyOverrides() {
        guard let neon = EffectPresetLibrary.preset(id: "neon") else {
            Issue.record("missing neon preset")
            return
        }
        let glowOverride = EffectPresetLibrary.apply(
            neon,
            overrides: [EffectPresetOverride(kind: .glow, amount: 20, intensity: 2)]
        )
        let glow = glowOverride.first { $0.kind == .glow }
        #expect(glow?.amount == 20)
        #expect(glow?.intensity == 2)
        let untouched = glowOverride.filter { $0.kind != .glow }
        #expect(untouched == neon.effects.filter { $0.kind != .glow })
        assertBounded(glowOverride, source: "neon-override")

        let clampedHigh = EffectPresetLibrary.apply(
            neon,
            overrides: [EffectPresetOverride(amount: 1_000, intensity: 99, angle: 999, seed: 999_999)]
        )
        for effect in clampedHigh {
            #expect(effect.amount == effect.kind.amountRange.upperBound)
            #expect(effect.intensity == 4)
            #expect(effect.angle == 360)
            #expect(effect.seed == 100_000)
        }
        assertBounded(clampedHigh, source: "neon-clamped-high")

        let clampedLow = EffectPresetLibrary.apply(
            neon,
            overrides: [EffectPresetOverride(amount: -100, intensity: -5, angle: -10, seed: -20)]
        )
        for effect in clampedLow {
            #expect(effect.amount == effect.kind.amountRange.lowerBound)
            #expect(effect.intensity == 0)
            #expect(effect.angle == 0)
            #expect(effect.seed == 0)
        }
        assertBounded(clampedLow, source: "neon-clamped-low")

        let nonFinite = EffectPresetLibrary.apply(
            neon,
            overrides: [EffectPresetOverride(amount: .nan, intensity: .infinity, angle: -.infinity)]
        )
        #expect(nonFinite == neon.effects)

        let seeded = EffectPresetLibrary.apply(
            neon,
            overrides: [EffectPresetOverride(kind: .chromaticAberration, angle: 180, seed: 42)]
        )
        let chromatic = seeded.first { $0.kind == .chromaticAberration }
        #expect(chromatic?.seed == 42)
        #expect(chromatic?.angle == 180)
        #expect(neon.effects.first { $0.kind == .chromaticAberration }?.seed != 42)
    }

    @Test("overrides apply in order and a nil kind targets every effect")
    func overrideOrdering() {
        guard let softGlow = EffectPresetLibrary.preset(id: "softGlow") else {
            Issue.record("missing softGlow preset")
            return
        }
        let sequential = EffectPresetLibrary.apply(
            softGlow,
            overrides: [
                EffectPresetOverride(kind: .glow, amount: 12),
                EffectPresetOverride(kind: .glow, amount: 24, intensity: 3),
                EffectPresetOverride(amount: 2)
            ]
        )
        #expect(sequential.contains { $0.kind == .glow && $0.amount == 2 && $0.intensity == 3 })
        #expect(sequential.contains { $0.kind == .blur && $0.amount == 2 })
        #expect(sequential.contains { $0.kind == .chromaticAberration && $0.amount == 2 })
        // Grain clamps at 1.0, its kind's upper bound.
        #expect(sequential.contains { $0.kind == .grain && $0.amount == 1.0 })
        assertBounded(sequential, source: "softGlow-sequential")
        let globalOnly = EffectPresetLibrary.apply(id: "softGlow", overrides: [EffectPresetOverride(amount: 2)])
        let expectedGlobal = EffectPresetLibrary.apply(softGlow, overrides: [EffectPresetOverride(amount: 2)])
        #expect(globalOnly == expectedGlobal)
        #expect(globalOnly.contains { $0.kind == .grain && $0.amount == 1.0 })
    }

    @Test("presets and overrides round-trip through JSON")
    func codableRoundTrip() throws {
        let presets = EffectPresetLibrary.all()
        let data = try JSONEncoder().encode(presets)
        let decoded = try JSONDecoder().decode([EffectPreset].self, from: data)
        #expect(decoded == presets)

        let overrides = [
            EffectPresetOverride(),
            EffectPresetOverride(kind: .grain, amount: 0.4, seed: 7),
            EffectPresetOverride(amount: 1.5, intensity: 2, angle: 90)
        ]
        let overrideData = try JSONEncoder().encode(overrides)
        let decodedOverrides = try JSONDecoder().decode([EffectPresetOverride].self, from: overrideData)
        #expect(decodedOverrides == overrides)

        let categories = EffectPresetCategory.allCases
        let categoryData = try JSONEncoder().encode(categories)
        #expect(try JSONDecoder().decode([EffectPresetCategory].self, from: categoryData) == categories)
    }

    @Test("more than sixteen effects are truncated on init and on decode")
    func maxEffectsEnforced() throws {
        guard let base = EffectPresetLibrary.preset(id: "cinematic")?.effects.first else {
            Issue.record("missing cinematic preset")
            return
        }
        let oversized = Array(repeating: base, count: 20)
        let preset = EffectPreset(
            id: "oversized",
            name: "超限",
            category: .stylized,
            effects: oversized
        )
        #expect(preset.effects.count == EffectPreset.maxEffects)
        let applied = EffectPresetLibrary.apply(preset)
        #expect(applied.count == EffectPreset.maxEffects)
        assertBounded(applied, source: "oversized")

        struct RawPreset: Encodable {
            let id: String
            let name: String
            let category: EffectPresetCategory
            let effects: [ClipEffect]
        }
        let raw = RawPreset(id: "raw", name: "原始", category: .cinematic, effects: oversized)
        let data = try JSONEncoder().encode(raw)
        let decoded = try JSONDecoder().decode(EffectPreset.self, from: data)
        #expect(decoded.effects.count == EffectPreset.maxEffects)
        #expect(decoded.id == "raw")
        #expect(decoded.name == "原始")
        #expect(decoded.category == .cinematic)
    }
}
